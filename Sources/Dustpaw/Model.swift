import Foundation
import Observation

/// What the avatar feels and says.
struct Mood: Equatable {
    enum Level { case good, warning, critical, busy, asleep }
    /// What the cat does: the names in Avatar/cat.js.
    enum Act: String, CaseIterable { case clean, busy, hunting, eating, asking, cheering, worried, failed, asleep }
    var level: Level
    var act: Act
    var title: String
    var detail: String
}

/// Where a figure turns amber, then red: the same in Overview and in the menu bar. nil is fine.
enum Mark {
    /// Same threshold as Mole: 90% used and less than 30 GB free.
    static func disk(_ percent: Double, free: Double) -> Mood.Level? { percent >= 90 && free < 30e9 ? .critical : percent >= 80 ? .warning : nil }
    static func battery(_ percent: Double, isPlugged: Bool) -> Mood.Level? { isPlugged || percent > 20 ? nil : percent > 10 ? .warning : .critical }
    /// A chip slows down on its own a little over 100 °C.
    static func heat(_ celsius: Double) -> Mood.Level? { celsius >= 100 ? .critical : celsius >= 85 ? .warning : nil }
    /// In Mbps. Under 10 a home feels it, from 50 all of it is fine. Sending takes less.
    static func speed(_ value: Double, _ way: SpeedTest.Phase = .download) -> Mood.Level {
        let (fine, slow) = way == .download ? (50.0, 10.0) : (20.0, 5.0)
        return value >= fine ? .good : value >= slow ? .warning : .critical
    }
}

/// Something about the Mac that deserves attention, worst first.
struct Issue: Equatable {
    enum Subject { case disk, memory, processor, battery }
    let level: Mood.Level
    let subject: Subject
    /// Short form, next to the subject's name.
    let word: String
    let title: String
    let detail: String

    static func all(in s: Snapshot) -> [Issue] {
        var issues: [Issue] = []
        if let disk = s.disk {
            let free = "\(bytes(disk.total - disk.used)) free of \(bytes(disk.total))."
            if let smart = disk.smartStatus?.lowercased(), smart.contains("fail") {
                issues.append(Issue(level: .critical, subject: .disk, word: "failing?", title: "Your disk shows signs of failure.", detail: "Back up your files right now."))
            }
            if let level = Mark.disk(disk.usedPercent, free: disk.total - disk.used) {
                let word = level == .critical ? "almost full" : "filling up"
                issues.append(Issue(level: level, subject: .disk, word: word, title: "Your disk is \(word).", detail: free))
            }
        }
        if s.memory.pressure == "critical" {
            issues.append(Issue(level: .critical, subject: .memory, word: "maxed out", title: "Memory is maxed out.", detail: "Quit the apps that use the most memory."))
        } else if s.memory.pressure == "warn" {
            issues.append(Issue(level: .warning, subject: .memory, word: "tight", title: "Memory is under pressure.", detail: "Quit the apps you’re not using."))
        }
        if let alert = s.processAlerts?.first {
            issues.append(Issue(level: .warning, subject: .processor, word: "running hot", title: "An app is using too much processor.", detail: "\(alert.name ?? "An app") has kept the processor busy for several minutes."))
        }
        if let battery = s.batteries?.first {
            if let level = Mark.battery(battery.percent, isPlugged: battery.status != "discharging") {
                let word = level == .critical ? "almost empty" : "low"
                issues.append(Issue(level: level, subject: .battery, word: word, title: "The battery is \(word).", detail: "Plug in your Mac."))
            }
            if battery.capacity > 0, battery.capacity < 80 {
                issues.append(Issue(level: .warning, subject: .battery, word: "worn", title: "The battery is worn.", detail: "It holds \(battery.capacity)% of its original capacity."))
            }
        }
        return issues.filter { $0.level == .critical } + issues.filter { $0.level != .critical }
    }
}

/// What the sidebar opens.
enum Page: String, CaseIterable {
    case overview = "Overview", clean = "Clean", optimize = "Optimize", history = "History", calendar = "Calendar", files = "Files", dev = "AI and dev"
    /// Blocks that open, under the cat.
    var hasBlocks: Bool { [.calendar, .files, .dev].contains(self) }
    /// A list takes the whole page: no cat on top.
    var isList: Bool { self != .overview && action == nil && !hasBlocks }
    var action: Action? { self == .clean ? .clean : self == .optimize ? .optimize : nil }
}
extension Action {
    var page: Page { self == .clean ? .clean : .optimize }
    var icon: Icon { self == .clean ? .brush : .sliders }
}

@MainActor @Observable
final class Model {

    private(set) var snapshot: Snapshot? { didSet { if hasFigures != (snapshot != nil) { hasFigures = snapshot != nil } } }
    /// For what only waits for the first figures: `snapshot` changes every 2 seconds, and draws again whatever reads it.
    private(set) var hasFigures = false
    private(set) var cpu: [Double] = []
    private(set) var memory: [Double] = []
    private(set) var down: [Double] = []
    private(set) var up: [Double] = []
    private(set) var read: [Double] = []
    private(set) var write: [Double] = []
    private(set) var heat: [Sensors.Heat] = []
    private(set) var graphics: [Double] = []
    private(set) var apps: [Sensors.App] = []
    private(set) var history: [History.Session] = []
    private(set) var streamError: String?
    /// Mole's first line has no battery, no process and no Bluetooth yet.
    private(set) var isComplete = false
    /// The ones this Mac had nothing for, last time. It hardly ever changes: the board is not laid out again with every figure.
    private var silent: Set<WidgetKind> = [.battery, .age, .disk, .category, .diskActivity, .uptime]
    private func hear(_ widgets: Set<WidgetKind>, isSilent: (WidgetKind) -> Bool) {
        let new = silent.subtracting(widgets).union(widgets.filter(isSilent))
        if new != silent { silent = new }
    }

    /// The user's own board, or nil for the one everybody starts with.
    private var ownBoard: Board?
    var isEditing = false { didSet { if isEditing { isMenuOpen = false; isArranging = false; tour = nil; Task { await sense()() } } } }
    /// A widget is held. Set to false, it goes back where it was.
    var isDragging = false
    /// The settings, over the page.
    var isMenuOpen = false { didSet { if isMenuOpen { tour = nil } } }
    /// The widgets of the menu bar, in place of the page.
    var isArranging = false { didSet { if isArranging { isMenuOpen = false; isEditing = false } } }
    /// What can go from AI and dev, step by step, over the window. It opens from there, in the window.
    var tour: CGPoint?
    /// Its button stands out for the first five visits, until the tour was seen. After that, only its icon is left.
    var isTourCalling: Bool { tourCalls < 6 }
    private(set) var tourCalls = 6 { didSet { defaults.set(tourCalls, forKey: "tourCalls") } }
    func callForTour() { tourCalls = min(defaults.integer(forKey: "tourCalls") + 1, 6) }
    func endTourCall() { tourCalls = 6 }
    /// Seen to the end: from then on, it opens on its summary.
    var isTourSeen: Bool { get { defaults.bool(forKey: "tourSeen") } set { defaults.set(newValue, forKey: "tourSeen") } }
    /// Escape closes what is on top first.
    var hasTop: Bool { card != nil || isCovered }
    /// Under one of the three, a run goes on: Escape does not stop it.
    var isCovered: Bool { isMenuOpen || isArranging || tour != nil }

    /// The run going on, or the one that failed.
    private(set) var run: Run?
    private(set) var failure: String?
    /// The chosen files Mole's log says are gone, and what that frees so far.
    private(set) var eaten: Set<Report.Pick> = []
    private(set) var freed = 0.0
    /// A cleanup went well a moment ago: the cat keeps the stage before the cards come.
    private(set) var isCelebrating = false
    /// The user stopped a cleanup, and Mole is not gone yet.
    private(set) var isStopping = false
    private(set) var page = Page.overview
    /// Where the menu points: at once, when `page` waits for the old one to be out of sight.
    private(set) var heading = Page.overview
    /// The blocks opened on this page, one inside the other.
    private(set) var trail: [String] = []
    /// The colour someone clicked: the list opens on it.
    private(set) var state: Block.State?
    /// What someone looked for: the list opens on it.
    private(set) var sought: String?
    /// How many times someone asked for only what has an update: the list turns to it, even when it is already there.
    private(set) var updatesAsked = 0
    func open(_ trail: [String], state: Block.State? = nil, sought: String? = nil, onlyUpdates: Bool = false) {
        (self.state, self.sought, updatesAsked, self.trail) = (state, sought, onlyUpdates ? updatesAsked + 1 : 0, trail)
    }

    /// What was open may be deleted, or gone at the next reading. Left in the path, each click would add to it and lead nowhere.
    func cut(to root: Block?) { if let left = root?.left(of: trail), left != trail { open(left) } }

    struct Place: Equatable { let page: Page, trail: [String] }
    /// The ones that led here from another page, where each led, and what puts back the view it changed there.
    private var doors: [(from: Place, to: [String], undo: () -> Void)] = []
    /// Through a door, to what another page lists. The menu forgets it.
    func visit(_ page: Page, _ trail: [String] = [], old report: Report? = nil, sought: String? = nil, onlyUpdates: Bool = false, undo: @escaping () -> Void = {}) {
        // The second click of two: the page is on its way out, and its view has changed already.
        guard heading == self.page else { return }
        let all = doors + [(Place(page: self.page, trail: self.trail), trail, undo)]
        go(page, old: report) { [self] in open(trail, sought: sought, onlyUpdates: onlyUpdates); doors = all }
    }
    /// Whether the way back is out by the door, not up.
    func isLeaving(_ root: Block?) -> Bool { doors.last.map { $0.to == trail || root?.steps(trail).isEmpty != false } ?? false }
    /// Where the way back leads: up, or out by the door. Nil at the top of a page.
    func behind(_ root: Block?) -> Place? { isLeaving(root) ? doors.last!.from : root?.steps(trail).last.map { Place(page: page, trail: $0) } }
    func goBack(_ root: Block?) {
        guard let place = behind(root) else { return }
        guard isLeaving(root) else { return open(place.trail) }
        let door = doors.last!, others = Array(doors.dropLast())
        go(place.page) { [self] in door.undo(); open(place.trail); doors = others }
    }
    /// Hides the page, makes the change, shows it again. The window sets it: without one, there is nothing to hide.
    @ObservationIgnored var turn: (@escaping () -> Void) -> Void = { $0() }
    /// Finished while their page was closed: the cat tells about them on Overview.
    private(set) var news: [Report] = []
    /// The second half of a checkup.
    var next: Action?
    /// The pointer is on the checkup button: the menu shows what it goes through.
    var isPointing = false
    /// Just scanned: a check in the menu, until the whole checkup is over.
    private(set) var checked: Set<Action> = []
    /// An older report, opened from the history: it stays as it was, whatever Mole does meanwhile.
    private var reopened: Report?
    var isOld: Bool { reopened != nil }
    /// The pages that show their last report. It leaves with the page or with Done, and stays in the history.
    private var shown: Set<Action> = []
    /// The files to clean. Without a word from the user, only what is safe.
    var selection: Set<Report.Pick> = []
    /// The card opened to see its files.
    var card: String?
    /// Those of the past month, oldest first.
    private(set) var reports: [Report]

    private var applied: Report.ID?
    private let file: URL
    private let defaults: UserDefaults
    private let sensors: @Sendable (Set<WidgetKind>) -> Sensors.Reading
    private let mole: String?
    private let yourCall: YourCall
    /// How long nobody has to look before Mole stops reading the figures.
    private let patience: Duration
    /// What the tools of a developer left behind, looked for while Mole scans.
    private let leftovers: () async -> [Leftover]
    /// Asked before something of the user's own is ticked.
    var question: YourCall.Question?
    /// What has to close before that question.
    private(set) var closing: Closing?
    /// What the user was told, for each thing ticked.
    private var told: [Report.Pick: [Repos.Risk]] = [:]
    /// Clicked, and the question is on its way. One at a time.
    private(set) var asking: [Report.Pick] = []
    private var asks: Task<Void, Never>?
    /// Mole is done, the Trash is next: too late to stop.
    private(set) var isMoving = false
    private var stream: Task<Void, Never>?
    private var work: Task<Void, Never>?
    /// Mole's own log of what it deletes.
    private var log: String?

    var hasMole: Bool { mole != nil }
    var isRunning: Bool { run != nil && failure == nil }

    init(file: URL = .applicationSupportDirectory.appending(path: "Dustpaw/reports.json"), defaults: UserDefaults = .standard, mole: String? = Mole.executable, yourCall: YourCall = YourCall(), patience: Duration = .seconds(120), leftovers: @escaping () async -> [Leftover] = { [] }, sensors: @escaping @Sendable (Set<WidgetKind>) -> Sensors.Reading = Sensors.read) {
        self.file = file
        self.defaults = defaults
        self.mole = mole
        self.yourCall = yourCall
        self.patience = patience
        self.leftovers = leftovers
        self.sensors = sensors
        ownBoard = defaults.stringArray(forKey: "widgets").flatMap(Board.init(saved:))
        reports = (try? JSONDecoder().decode([Report].self, from: Data(contentsOf: file))) ?? []
        selection = Self.safest(pending(.clean))
        forget()
    }

    private static func safest(_ report: Report?) -> Set<Report.Pick> { report?.picks(.safe) ?? [] }

    // MARK: pages

    /// The run and the report of the open page.
    var current: Run? { run?.action == page.action && !isOld ? run : nil }
    var report: Report? { page.action.flatMap { action in reopened ?? (shown.contains(action) ? reports.last { $0.action == action } : nil) } }
    /// The last cleanup or tune-up of the open page.
    var last: Report? { page.action.flatMap { action in reports.last { $0.action == action && !$0.isPreview } } }
    /// The one to read first.
    var unread: Report? { news.first(where: \.canApply) ?? news.last }

    /// Its page is open, and not under an older report.
    private func isOpen(_ action: Action) -> Bool { page == action.page && !isOld }

    /// `then` is for what starts on that page: seen from the old one, it would change it on its way out.
    func go(_ page: Page, old report: Report? = nil, then: @escaping () -> Void = {}) {
        isMenuOpen = false
        isArranging = false
        tour = nil
        // A page still on its way in goes first, or it would come after this one.
        let isTurning = heading != self.page
        // An older report is still the history.
        heading = report == nil ? page : .history
        // The pages of blocks share one place: they only cross-fade.
        change(unseen: isTurning || report != nil || (page == self.page ? isCelebrating || isOld : !(page.hasBlocks && self.page.hasBlocks))) { [self] in
            // A failure has been read once its page is left.
            if failure != nil, page != self.page, current != nil { run = nil; failure = nil }
            // A run going on still needs the report it comes from.
            if let action = self.page.action, page != self.page, !isOld, current == nil { shown.remove(action) }
            // Dustpaw may stay open for weeks.
            forget()
            reopened = report
            card = nil
            callOff()
            isCelebrating = false
            isPointing = false
            if page != .overview { isEditing = false }
            self.page = page
            open([])
            doors = []
            if let action = page.action, !isOld {
                news.removeAll { $0.action == action }
                if pending(action) != nil { shown.insert(action) }
            }
            then()
        }
    }
    /// The report is read: back to the big cat.
    func close() {
        change(unseen: hasCards) { [self] in
            if let action = page.action { shown.remove(action) }
            card = nil
            callOff()
            isCelebrating = false
        }
    }
    /// A scan that can still be used opens on its own page. Either way, back leads where the click was.
    func open(_ report: Report) { visit(report.action.page, old: report.id == pending(report.action)?.id ? nil : report) }
    /// Every change that moves the cat goes through here.
    private func change(unseen: Bool, _ change: @escaping () -> Void) { if unseen { turn(change) } else { change() } }
    private var hasCards: Bool { report.map { !$0.isEmpty } ?? false }

    // MARK: live metrics

    /// The main button of Overview. When Mole stops on its own, nothing else starts the figures again.
    enum Lead: Equatable { case progress(Action), report(Action), restart, checkup }
    var lead: Lead {
        if isRunning, let run { return .progress(run.action) }
        if failure == nil, let unread { return .report(unread.action) }
        return streamError == nil ? .checkup : .restart
    }

    func start() {
        guard hasMole, stream == nil else { return }
        // Left over if Dustpaw was killed during a clean.
        if !isRunning { Shield().lower() }
        listen()
        Task { await loadHistory() }
    }

    /// Mole's figures, a line every 2 seconds.
    func listen() {
        guard hasMole, stream == nil else { return }
        streamError = nil
        // The graphs have no hour: what they show from before would be older than they say.
        isNewCurve = isComplete
        stream = Task {
            do {
                var lines = 0
                for try await line in Mole.lines(["status", "--watch", "--interval", "2s"], executable: mole) where !Task.isCancelled {
                    lines += 1
                    await take(try Snapshot.decode(line), isFirst: lines == 1)
                }
                if !Task.isCancelled { streamError = "" }
            } catch {
                if !Task.isCancelled { streamError = error.localizedDescription }
            }
            if !Task.isCancelled { stream = nil }
        }
    }

    /// One line of Mole, and what macOS adds to it.
    func take(_ s: Snapshot, isFirst: Bool = false) async {
        // After a rest, what is on screen says more than a first line.
        if isFirst, isComplete { return }
        let sensed = await sense()
        // Mole was stopped meanwhile: an old figure would come among the new ones.
        guard !Task.isCancelled else { return }
        let show = { [self] in
            if isNewCurve { (cpu, memory, down, up, read, write, heat, graphics, isNewCurve) = ([], [], [], [], [], [], [], [], false) }
            sensed()
            snapshot = s
            isComplete = !isFirst
            cpu = (cpu + [s.cpu.usage]).suffix(60)
            memory = (memory + [s.memory.usedPercent]).suffix(60)
            down = (down + [s.network?.reduce(0) { $0 + $1.rxRateMbs } ?? 0]).suffix(60)
            up = (up + [s.network?.reduce(0) { $0 + $1.txRateMbs } ?? 0]).suffix(60)
            read = (read + [s.diskIo?.readRate ?? 0]).suffix(60)
            write = (write + [s.diskIo?.writeRate ?? 0]).suffix(60)
            let hasBattery = s.batteries?.isEmpty == false || (isFirst && s.hardware.model.hasPrefix("MacBook"))
            hear([.battery, .age, .disk, .category, .diskActivity, .uptime]) {
                switch $0 {
                case .battery: !hasBattery
                case .age: !hasBattery || (!isFirst && s.batteries?.first?.cycleCount == nil)
                case .diskActivity: s.diskIo == nil
                case .uptime: s.uptime?.isEmpty != false
                default: s.disk == nil
                }
            }
        }
        if isOutOfSight { late = (late + [show]).suffix(60) } else { show() }
    }
    /// Covered, minimised, or the screen is off: SwiftUI would draw every figure all the same. They wait, and none is missing from the graphs. After a while, Mole rests too: a scan or a cleanup is not its business.
    @ObservationIgnored var isOutOfSight = false {
        didSet {
            guard isOutOfSight != oldValue else { return }
            rest?.cancel()
            guard !isOutOfSight else { return rest = Task { try? await Task.sleep(for: patience); if !Task.isCancelled, stream != nil { stream?.cancel(); stream = nil; isResting = true } } }
            late.forEach { $0() }
            late = []
            if isResting { isResting = false; listen() }
        }
    }
    @ObservationIgnored private var late: [() -> Void] = []
    @ObservationIgnored private var rest: Task<Void, Never>?
    @ObservationIgnored private var isResting = false
    @ObservationIgnored private var isNewCurve = false

    @discardableResult
    private func loadHistory() async -> History? {
        guard let json = try? await Mole.output(["history", "--json", "--limit", "200"], executable: mole), let new = try? History.decode(json) else { return nil }
        history = new.sessions
        log = new.logs?.operations ?? log
        return new
    }

    // MARK: the board

    /// A widget this Mac can fill.
    func canShow(_ widget: WidgetKind) -> Bool { !silent.contains(widget) }

    private var wholeBoard: Board { ownBoard ?? .standard(canShow: canShow) }
    /// What is on screen.
    var board: Board { Board(places: wholeBoard.places.filter { canShow($0.key) }) }
    var library: [WidgetKind] {
        let places = board.places
        return WidgetKind.allCases.filter { canShow($0) && places[$0] == nil }
    }
    var isStandard: Bool { board == .standard(canShow: canShow) }

    func arrange(_ new: Board) {
        // The ones this Mac cannot fill today keep their place, or take a free one.
        let whole = wholeBoard
        saveBoard(whole.widgets.filter { !canShow($0) }.reduce(new) { $0.adding($1, size: whole.places[$1]!.size, at: whole.places[$1]!.spot) ?? $0 })
    }
    func restoreBoard() { saveBoard(nil) }
    private func saveBoard(_ board: Board?) {
        ownBoard = board
        defaults.set(board?.saved, forKey: "widgets")
    }

    /// Escape: first what is held goes back, then the library closes.
    func stepBack() { if isDragging { isDragging = false } else { isEditing = false } }
    func toggleEditing() {
        guard !isEditing else { return isEditing = false }
        go(.overview)
        isEditing = snapshot != nil
    }

    /// Asks macOS only for what is on the board, or in the open library. Returns what puts the answer on screen.
    private func sense() async -> () -> Void {
        let all: Set<WidgetKind> = [.temperature, .graphics, .appMemory]
        let wanted = isEditing || snapshot == nil ? all : all.intersection((ownBoard ?? .standard { _ in true }).places.keys)
        let new = wanted.isEmpty ? .init() : await Task.detached(priority: .utility) { [sensors] in sensors(wanted) }.value
        return { [self] in
            hear(wanted) { $0 == .temperature && new.heat == nil || $0 == .graphics && new.graphics == nil }
            heat = new.heat.map { (heat + [$0]).suffix(60) } ?? []
            graphics = new.graphics.map { (graphics + [$0]).suffix(60) } ?? []
            apps = new.apps
        }
    }

    // MARK: actions

    func preview(_ action: Action) {
        guard !isRunning else { return }
        next = nil
        // On the same page, the way back stays.
        let kept = page == action.page ? doors : []
        go(action.page) { [self] in doors = kept; launch(scan(action)) }
    }
    /// Both scans in a row. Neither changes anything.
    func checkup() {
        guard !isRunning else { return }
        go(.overview) { [self] in
            news = []
            next = .optimize
            launch(scan(.clean, isCheckup: true))
        }
    }
    private func scan(_ action: Action, isCheckup: Bool = false) -> Run {
        var run = Run(action: action, isPreview: true, expectedSections: reports.last { $0.action == action }?.sections)
        run.isCheckup = isCheckup
        return run
    }

    /// Keeps the report, and announces it when its page is closed. Returns what is left of a checkup.
    @discardableResult
    func finish(_ report: Report) -> Action? {
        reports.append(report)
        shown.insert(report.action)
        save()
        if report.action == .clean, report.isPreview { selection = Self.safest(report); told = [:]; question = nil }
        run = nil
        isStopping = false
        if !isOld { card = nil }
        isCelebrating = report.wentWell && isOpen(report.action)
        if isCelebrating { Task { try? await Task.sleep(for: .seconds(2.8)); change(unseen: isCelebrating && hasCards) { self.isCelebrating = false } } }
        if !isOpen(report.action) { news.append(report) }
        if report.isPreview {
            checked.insert(report.action)
            if next == nil { Task { try? await Task.sleep(for: .seconds(1.8)); checked = [] } }
        }
        defer { next = nil }
        return next
    }

    /// The end of a run: its cards take the place of the cat, unless there is none, or something to celebrate first.
    func end(_ report: Report) {
        let bringsCards = isOpen(report.action) && !report.isEmpty && !report.wentWell
        // In one go when the next scan has to hide something: apart, nothing would run in between.
        change(unseen: bringsCards || (next.map(isOpen) == true && !isOnStage)) { [self] in if let next = finish(report) { launch(scan(next, isCheckup: true)) } }
    }

    /// The last preview, as long as it can be trusted: under an hour old, and nothing was applied since.
    func pending(_ action: Action) -> Report? {
        guard let last = reports.last(where: { $0.action == action }), last.id != applied, last.canApply, last.date > .now - 3600 else { return nil }
        return last
    }

    /// Only reachable once that preview is on screen and the user confirmed.
    func apply() {
        guard let report, report.id == pending(report.action)?.id else { return }
        guard report.action == .optimize || report.deletes(selection) || !report.binned(selection).isEmpty else { return }
        launch(Run(action: report.action, isPreview: false, expectedSections: report.sections), from: report)
    }

    /// What is the user's own comes with a question first. Unticking never does.
    func tick(_ picks: [Report.Pick], _ isOn: Bool) {
        // One change for all of them: each one redraws the page.
        guard isOn else { selection.subtract(picks); return }
        let own = Set((report?.block(.yours)?.rows ?? []).filter(\.canGo).flatMap(\.picks)), new = picks.filter { !selection.contains($0) }, asked = new.filter(own.contains)
        selection.formUnion(new.filter { !own.contains($0) })
        // One question for all the files of a card, and one at a time. Another card ends the wait for an app.
        guard !asked.isEmpty, asking.isEmpty || closing != nil && asking != asked else { return }
        callOff()
        asking = asked
        asks = Task { await ask(asked) }
    }
    /// The question belongs to what was on screen: it never comes later, out of nowhere.
    func callOff() {
        asks?.cancel()
        (asks, asking, closing, question) = (nil, [], nil, nil)
    }
    /// Everything, unless everything is ticked already.
    func toggle(_ picks: [Report.Pick]) { tick(picks, !selection.isSuperset(of: picks)) }
    private func ask(_ picks: [Report.Pick]) async {
        // Called off, it touches nothing: another one may be on its way.
        if Task.isCancelled { return }
        defer { if !Task.isCancelled { asking = [] } }
        guard let row = report?.block(.yours)?.rows.first(where: { $0.name == picks[0].card }) else { return }
        closing = yourCall.closing(row.name)
        await closing?.wait()
        if Task.isCancelled { return }
        let question = await yourCall.question(row, picks)
        if !Task.isCancelled { (closing, self.question) = (nil, question) }
    }
    func include(_ question: YourCall.Question) {
        selection.formUnion(question.files.map { Report.Pick(card: question.card, file: $0.name) })
        told.merge(question.told) { $1 }
    }

    func cancel() {
        next = nil
        checked = []
        work?.cancel()
        // What is already deleted has to be told: the report comes once Mole is gone.
        if let run, !run.isPreview, failure == nil { isStopping = true; return }
        work = nil
        change(unseen: current != nil && hasCards) { [self] in run = nil; failure = nil }
        Task { await loadHistory() }
    }

    /// The history goes back one month.
    private static var start: Date { Calendar.current.date(byAdding: .month, value: -1, to: .now)! }
    /// Dustpaw's own reports are removed for good. Mole's log is Mole's: `sessions` only leaves its older lines out.
    private func forget() {
        let start = Self.start, recent = reports.filter { $0.date > start }
        if recent.count < reports.count { reports = recent; save() }
    }

    /// Mole's own, and what went to the Trash without it.
    var sessions: [History.Session] {
        let start = Self.start
        let own = reports.filter(\.isWithoutMole).map { History.Session(command: "clean", runId: $0.id.uuidString, endedAt: Mole.dates.string(from: $0.date), items: nil, size: nil) }
        return (own.isEmpty ? history : (history + own).sorted { $0.date > $1.date }).filter { $0.date > start }
    }

    /// Mole's end falls within the run of the report, or its start when it was stopped: two short runs may follow each other closely.
    func report(for session: History.Session) -> Report? {
        guard let date = session.ended ?? session.started else { return nil }
        return reports.first {
            $0.action == session.action && $0.isPreview == session.isPreview && (session.ended != nil || $0.stop != nil && !session.isPreview)
                // Mole leaves out the fractions of a second.
                && (0...($0.seconds ?? 15) + 1).contains($0.date.timeIntervalSince(date))
        }
    }

    /// Sets up Mole's protection list so that it cleans `selection` only. Throws rather than clean too much.
    private func protect(_ report: Report) async throws -> Shield {
        guard let path = report.listPath, let list = try? String(contentsOfFile: path, encoding: .utf8),
              let paths = report.protections(keepingAllBut: selection, list: list), !paths.contains("/") else { throw Shield.Failure() }
        let shield = Shield(folder: URL(fileURLWithPath: path).deletingLastPathComponent())
        do { try await shield.raise(paths) } catch { throw Shield.Failure() }
        return shield
    }

    private func launch(_ new: Run, from preview: Report? = nil) {
        // What was confirmed, and nothing ticked while the page fades out.
        let confirmed = selection
        change(unseen: isOpen(new.action) && !isOnStage) { [self] in
            if preview != nil { selection = confirmed }
            begin(new, from: preview)
        }
    }
    private func begin(_ new: Run, from preview: Report?) {
        guard !isRunning else { return }
        callOff()
        if let preview { applied = preview.id }
        failure = nil
        if !new.isCheckup || new.action == .clean { checked = [] }
        run = new
        eaten = []; freed = 0
        isCelebrating = false
        news.removeAll { $0.action == new.action }
        let kept = preview?.kept(without: selection) ?? []
        let promised = preview?.listPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }.map { preview!.promised(selection, list: $0) } ?? []
        let bin = preview?.binned(selection) ?? []
        // Only the user's own things: Mole has nothing to do.
        if let preview, preview.action == .clean, !preview.deletes(selection) {
            work = Task {
                let (moved, refused) = await move(bin)
                end(Report(new, kept: kept, planned: preview, binned: moved, refused: refused))
            }
            return
        }
        let (gone, exit) = AsyncStream<Void>.makeStream()
        if let preview, new.action == .clean { Task { await watch(new, preview.owned(promised), promised) } }
        let search = new.isPreview && new.action == .clean ? Task { await leftovers() } : nil
        work = Task {
            var stop: String?, hasStarted = false
            do {
                var shield: Shield?
                if let preview, !kept.isEmpty { shield = try await protect(preview) }
                if Task.isCancelled { shield?.lower() } else {
                    hasStarted = true
                    for try await line in Mole.lines([new.action.rawValue] + (new.isPreview ? ["--dry-run"] : []), executable: mole, adding: (shield == nil ? [:] : Shield.environment).merging(new.isPreview ? [:] : Mole.patience) { $1 }, onExit: { [shield] in shield?.lower(); exit.finish() }) {
                        if Task.isCancelled { break }
                        run?.ingest(line)
                    }
                }
            } catch { stop = error.localizedDescription }
            if new.isPreview {
                if Task.isCancelled { return }
                // Mole also exits with an error when a single task failed: its summary tells us it went to the end.
                guard let done = run, done.isComplete else { next = nil; checked = []; return failure = stop ?? "Mole stopped before the end." }
                let path = done.action == .clean ? done.listPath : nil
                // Mole says there are old build folders, but only this lists them. A dry run: nothing is deleted.
                let purge = done.steps.contains { $0.status == .review && $0.name == "Build artifacts" } ? try? await Mole.output(["purge", "--dry-run"], executable: mole) : nil
                let rows = await yourCall.cards(done.steps, purge: purge ?? ""), (leftovers, yours) = await yourCall.sort(search?.value ?? [], rows)
                await loadHistory()
                if Task.isCancelled { return }
                end(Report(done, items: path.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }.map { Item.preview($0) } ?? [], leftovers: leftovers, yours: yours))
            } else if hasStarted {
                let isStopped = Task.isCancelled
                // On its own: this task may be cancelled, and what was deleted must be told all the same.
                Task {
                    for await _ in gone {}
                    await close(promised, kept, bin, planned: preview, stop: run?.isComplete == true ? nil : isStopped ? "" : stop ?? "Mole stopped before the end.")
                }
            } else if Task.isCancelled {
                // Stopped before Mole started: the report can still be used.
                change(unseen: current != nil) { [self] in run = nil; isStopping = false; applied = nil }
            } else { failure = stop }
        }
    }

    /// Follows the log while Mole cleans: it is the only place where each deletion is written, when it happens.
    private func watch(_ new: Run, _ files: [Report.Pick: [Item]], _ promised: [Item]) async {
        if log == nil { await loadHistory() }
        guard let log else { return }
        var last: String?
        while isRunning, run?.started == new.started {
            // Years of cleanups may come before: only the end can be about this one.
            let text = await Task.detached(priority: .utility) { Self.tail(of: log) }.value
            if text != last {
                last = text
                let (gone, bytes) = await Task.detached(priority: .utility) {
                    let left = Set(Item.undone(text, since: new.started, of: promised).map(\.path))
                    return (Set(files.filter { !$0.value.contains { left.contains($0.path) } }.keys), Item.removed(text, since: new.started).reduce(0) { $0 + $1.bytes })
                }.value
                guard isRunning, run?.started == new.started else { return }
                if gone != eaten { eaten = gone }
                if bytes != freed { freed = bytes }
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }
    nonisolated static func tail(of path: String, most: UInt64 = 4_000_000) -> String {
        guard let file = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? file.close() }
        let end = (try? file.seekToEnd()) ?? 0
        try? file.seek(toOffset: end > most ? end - most : 0)
        return String(decoding: (try? file.readToEnd()) ?? Data(), as: UTF8.self)
    }

    /// The report of a real run, from what Mole wrote in its log.
    private func close(_ promised: [Item], _ kept: [Report.Row], _ bin: [Report.Row], planned: Report?, stop: String?) async {
        let path = await loadHistory()?.logs?.operations
        guard let done = run else { return }
        // Stopped while Mole was finishing: the Trash part is still off.
        let stop = stop ?? (isStopping && !bin.isEmpty ? "" : nil)
        let log = done.action == .clean ? path.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? "" : ""
        let left = Item.left(log, since: done.started, of: promised), failed = Set(left.flatMap { Item.above($0.item.path) })
        let undone = stop == nil ? [] : Item.undone(log, since: done.started, of: promised).filter { !failed.contains($0.path) }
        // After Mole, which may have emptied the Trash. And only if it went to the end.
        let (moved, refused) = stop == nil ? await move(bin) : ([], bin)
        end(Report(done, items: Item.removed(log, since: done.started, of: promised), left: left, undone: undone, kept: kept, planned: planned, stop: stop, binned: moved, refused: refused))
    }

    private func move(_ bin: [Report.Row]) async -> (moved: [Report.Row], refused: [Report.Row]) {
        isMoving = !bin.isEmpty
        defer { isMoving = false }
        return await yourCall.move(bin, told: told)
    }

    private func save() {
        // Only the history's details are at stake: a full disk must not stop the app.
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(reports).write(to: file, options: .atomic)
    }

    // MARK: mood

    var issues: [Issue] { snapshot.map(Issue.all) ?? [] }

    var mood: Mood {
        if let reopened { return mood(of: reopened) }
        // Its words are next to it: see `BlocksHead`.
        if page.hasBlocks { return Mood(level: .good, act: .clean, title: page.rawValue, detail: "") }
        if let run, isRunning || page == .overview || run.action == page.action {
            if let failure { return Mood(level: .critical, act: .failed, title: "Something went wrong.", detail: failure) }
            // On its own page, the cat is at work too. Anywhere else, three dots.
            let act: Mood.Act = page == .overview ? .busy : run.isPreview || run.action == .optimize ? .hunting : .eating
            if isStopping { return Mood(level: .busy, act: act, title: "Stopping.", detail: "") }
            let title = switch (run.action, run.isPreview) {
            case (.clean, true): "Scanning your caches."
            case (.optimize, true): "Checking your system."
            case (.clean, false): "Cleaning up."
            case (.optimize, false): "Tuning things up."
            }
            return Mood(level: .busy, act: act, title: title, detail: isMoving ? "Moving the last files to the Trash." : !run.isPreview ? "Keep Dustpaw open until it’s done." : run.action == .clean ? "This takes 1 to 4 minutes." : "")
        }
        if page == .overview, let announcement { return announcement }
        if let action = page.action {
            if let report { return mood(of: report) }
            return action == .clean
                ? Mood(level: .good, act: .clean, title: "Free up some space.", detail: "Caches, logs and leftovers from deleted apps.")
                : Mood(level: .good, act: .clean, title: "Fix small macOS problems.", detail: "Blank icons, broken settings, slow search.")
        }
        if let streamError { return Mood(level: .critical, act: .failed, title: "Monitoring stopped.", detail: streamError) }
        guard snapshot != nil else { return Mood(level: .busy, act: .busy, title: "Looking at your Mac.", detail: "") }
        guard let worst = issues.first else {
            return Mood(level: .good, act: .clean, title: "All clean.", detail: "Disk, memory and battery are fine.")
        }
        return Mood(level: worst.level, act: .worried, title: worst.title, detail: worst.detail)
    }

    /// The unread results in one breath.
    private var announcement: Mood? {
        guard let unread else { return nil }
        guard news.count > 1, news.allSatisfy(\.isPreview) else { return mood(of: unread) }
        let toDo = news.filter(\.canApply)
        if toDo.isEmpty { return Mood(level: .good, act: .clean, title: "All clean.", detail: "Nothing to delete, nothing to fix.") }
        guard toDo.count > 1, let clean = toDo.first(where: { $0.action == .clean }), let optimize = toDo.first(where: { $0.action == .optimize }) else { return mood(of: toDo[0]) }
        return Mood(level: .busy, act: .asking, title: mood(of: clean).title, detail: "Also \(optimize.count == 1 ? "1 thing" : "\(optimize.count) things") to improve.")
    }

    private func mood(of report: Report) -> Mood {
        let isPending = report.id == pending(report.action)?.id
        // The party is for the run that just ended, not for one reopened from the history.
        let isNew = !isOld && report.date > .now - 60
        let old = "Report from \(day(report.date))."
        if let stop = report.stop {
            let freed = report.total.map { "\($0) already freed." }, still = report.block(.undone)?.bytes ?? 0
            guard stop.isEmpty else { return Mood(level: .critical, act: isNew ? .failed : .clean, title: "Something went wrong.", detail: "\(stop) \(freed ?? "")".trimmingCharacters(in: .whitespaces) + (isOld ? " \(old)" : "")) }
            guard report.action == .clean else {
                let planned = report.count + (report.block(.undone)?.rows.count ?? 0)
                return Mood(level: .warning, act: isNew ? .worried : .clean, title: "Stopped after \(report.count) of \(planned == 1 ? "1 fix" : "\(planned) fixes").", detail: isOld ? old : "")
            }
            return Mood(level: .warning, act: isNew ? .worried : .clean, title: "Stopped. \(freed ?? "Nothing was deleted.")", detail: isOld ? old : still > 0 ? "\(bytes(still)) you chose is still there." : "")
        }
        switch (report.action, report.isPreview) {
        case (.clean, true):
            let bin = report.binned(selection).reduce(0) { $0 + $1.bytes }
            guard let total = report.total else {
                if isPending { return Mood(level: .good, act: .clean, title: "No cache to delete.", detail: bin > 0 ? "\(bytes(bin)) to the Trash." : "The rest is your call.") }
                return Mood(level: .good, act: .clean, title: "All clean.", detail: isOld ? old : "There’s nothing to delete.")
            }
            if isOld { return Mood(level: .asleep, act: .clean, title: "\(total) found.", detail: old) }
            guard isPending else { return Mood(level: .asleep, act: .clean, title: "\(total) to free up.", detail: "\(old) Scan again to clean.") }
            let effect = report.block(.notice)?.bytes ?? 0
            if bin > 0 { return Mood(level: .busy, act: .asking, title: "\(total) to free up.", detail: "\(report.deletes(selection) ? "\(report.amount(of: selection.intersection(report.picks()))) to delete, " : "")\(bytes(bin)) to the Trash.") }
            return Mood(level: .busy, act: .asking, title: "\(total) to free up.",
                        detail: effect < 1e6 ? "All of it is safe to delete." : "\(bytes(report.block(.safe)?.bytes ?? 0)) safe to delete, \(bytes(effect)) with a side effect.")
        case (.optimize, true):
            guard report.count > 0 else { return Mood(level: .good, act: .clean, title: "Everything’s in order.", detail: isOld ? old : "Nothing to fix.") }
            if isOld { return Mood(level: .asleep, act: .clean, title: report.count == 1 ? "1 thing found." : "\(report.count) things found.", detail: old) }
            let title = report.count == 1 ? "1 thing to improve." : "\(report.count) things to improve."
            return isPending ? Mood(level: .busy, act: .asking, title: title, detail: "")
                : Mood(level: .asleep, act: .clean, title: title, detail: "\(old) Check again to apply them.")
        case (.clean, false) where report.block(.left) != nil || report.block(.undone) != nil:
            return Mood(level: .warning, act: .worried, title: report.total.map { "\($0) freed, but some files are left." } ?? (report.block(.binned) == nil ? "Nothing was moved." : "Not everything was moved."), detail: isOld ? old : "See why below.")
        case (.clean, false):
            if let bin = report.block(.binned)?.bytes {
                return Mood(level: .good, act: isNew ? .cheering : .clean, title: report.total.map { "\($0) freed." } ?? "\(bytes(bin)) in the Trash.",
                            detail: isOld ? old : report.total == nil ? "Empty it to free that space." : "\(bytes(bin)) more once you empty the Trash.")
            }
            let free = snapshot?.disk.map { "You now have \(bytes($0.total - $0.used)) free." } ?? ""
            return Mood(level: .good, act: isNew ? .cheering : .clean, title: report.total.map { "\($0) freed." } ?? "There was nothing to delete.", detail: isOld ? old : free)
        case (.optimize, false):
            return Mood(level: .good, act: isNew ? .cheering : .clean, title: "All tuned up.", detail: (report.count == 1 ? "1 improvement made." : "\(report.count) improvements made.") + (isOld ? " \(old)" : ""))
        }
    }
}

func day(_ date: Date) -> String { date.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "en_US"))) }

/// "today", "yesterday", then "Dec 14".
func dayName(_ date: Date) -> String {
    Calendar.current.isDateInToday(date) ? "today" : Calendar.current.isDateInYesterday(date) ? "yesterday" : date.formatted(.dateTime.day().month().locale(Locale(identifier: "en_US")))
}

#if DEBUG
/// Every line and every card writes one: SmoothTests counts them to know how much of a page was drawn.
@MainActor var sizesWritten = 0
#endif

/// Disks count in powers of 1000, memory in powers of 1024 (a 16 GB Mac must read 16 GB).
func bytes(_ value: Double, _ style: ByteCountFormatStyle.Style = .file) -> String {
    #if DEBUG
    if Thread.isMainThread { MainActor.assumeIsolated { sizesWritten += 1 } }
    #endif
    // Never broken over two lines, and the same space as in Mole's own figures. No regular expression: a list writes dozens of these for one image.
    let text = Int64(value).formatted(.byteCount(style: style).locale(english))
    return String(text.map { $0.isWhitespace ? "\u{00A0}" : $0 })
}

extension Run {
    /// Where Mole looks for caches, in its own order.
    static let areas: [(title: String, name: String, icon: Icon)] = [
        ("User essentials", "Caches and logs", .layers), ("App caches", "macOS caches", .laptop), ("Browsers", "Browser caches", .appWindow), ("Cloud & Office", "Office app caches", .wifi),
        ("Developer tools", "Developer caches", .terminal), ("Apps & utilities", "App caches", .layoutDashboard), ("Virtualization", "Virtual machines", .circuitBoard), ("Application Support", "App data", .database),
        ("App leftovers", "Files of deleted apps", .package), ("Apple Silicon updates", "Apple updates", .cpu), ("Device backups & firmware", "iPhone updates", .arrowDown),
        ("Time Machine", "Time Machine", .history), ("Large files", "Large files", .hardDrive), ("Project artifacts", "Build files", .folderGit),
    ]
}

/// Mole's section titles in plain words; an unknown one stays as Mole wrote it.
func label(section: String) -> String { sectionLabels[section] ?? Report.tasks[section]?.name ?? section }
private let sectionLabels = Dictionary(uniqueKeysWithValues: Run.areas.map { ($0.title, $0.name) })
