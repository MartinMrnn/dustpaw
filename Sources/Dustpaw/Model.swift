import Foundation
import Observation

/// What the avatar feels and says.
struct Mood: Equatable {
    enum Level { case good, warning, critical, busy, asleep }
    /// What the cat does: the names in Avatar/cat.js.
    enum Act: String, CaseIterable { case clean, busy, asking, cheering, worried, failed, asleep }
    var level: Level
    var act: Act
    var title: String
    var detail: String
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
            // Same threshold as Mole: 90% used and less than 30 GB free.
            if disk.usedPercent >= 90, disk.total - disk.used < 30e9 {
                issues.append(Issue(level: .critical, subject: .disk, word: "almost full", title: "Your disk is almost full.", detail: free))
            } else if disk.usedPercent >= 80 {
                issues.append(Issue(level: .warning, subject: .disk, word: "filling up", title: "Your disk is filling up.", detail: free))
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
            if battery.percent <= 10, battery.status == "discharging" {
                issues.append(Issue(level: .warning, subject: .battery, word: "almost empty", title: "The battery is almost empty.", detail: "Plug in your Mac."))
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
    case overview = "Overview", apps = "Apps", large = "Large files", old = "Old files", duplicates = "Duplicates", conversations = "Conversations", repos = "Repos", clean = "Clean", optimize = "Optimize", history = "History"
    /// A list takes the whole page: no cat on top.
    var isList: Bool { self != .overview && action == nil }
    var action: Action? { self == .clean ? .clean : self == .optimize ? .optimize : nil }
}
extension Action { var page: Page { self == .clean ? .clean : .optimize } }

@MainActor @Observable
final class Model {

    private(set) var snapshot: Snapshot?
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
    private(set) var isPaused = false
    /// Mole's first line has no battery, no process and no Bluetooth yet.
    private(set) var isComplete = false
    /// The ones macOS had nothing for, last time.
    private var silent: Set<WidgetKind> = []

    /// The user's own board, or nil for the one everybody starts with.
    private var ownBoard: Board?
    var isEditing = false { didSet { if isEditing { Task { await sense() } } } }
    /// A widget is held. Set to false, it goes back where it was.
    var isDragging = false

    /// The run going on, or the one that failed.
    private(set) var run: Run?
    private(set) var failure: String?
    private(set) var page = Page.overview
    /// Finished while their page was closed: the cat tells about them on Overview.
    private(set) var news: [Report] = []
    /// The second half of a checkup.
    var next: Action?
    /// An older report, opened from the history.
    private var reopened: Report?
    /// The verdicts to clean. Without a word from the user, only what is safe.
    var selection: Set<Report.Kind> = []
    /// The kept ones, oldest first.
    private(set) var reports: [Report]

    private var applied: Report.ID?
    private let file: URL
    private let defaults: UserDefaults
    private let sensors: @Sendable (Set<WidgetKind>) -> Sensors.Reading
    private var stream: Task<Void, Never>?
    private var work: Task<Void, Never>?

    var hasMole: Bool { Mole.executable != nil }
    var isRunning: Bool { run != nil && failure == nil }

    init(file: URL = .applicationSupportDirectory.appending(path: "Dustpaw/reports.json"), defaults: UserDefaults = .standard, sensors: @escaping @Sendable (Set<WidgetKind>) -> Sensors.Reading = Sensors.read) {
        self.file = file
        self.defaults = defaults
        self.sensors = sensors
        ownBoard = defaults.stringArray(forKey: "widgets").flatMap(Board.init(saved:))
        reports = (try? JSONDecoder().decode([Report].self, from: Data(contentsOf: file))) ?? []
        selection = Self.safest(pending(.clean))
    }

    private static func safest(_ report: Report?) -> Set<Report.Kind> { report?.choices.first.map { [$0.kind] } ?? [] }

    // MARK: pages

    /// The run and the report of the open page.
    var current: Run? { run?.action == page.action ? run : nil }
    var report: Report? { page.action.flatMap { action in reopened ?? reports.last { $0.action == action } } }
    /// The one to read first.
    var unread: Report? { news.first(where: \.canApply) ?? news.last }

    func go(_ page: Page) {
        // A failure has been read once its page is left.
        if failure != nil, page != self.page, run?.action == self.page.action { run = nil; failure = nil }
        reopened = nil
        if page != .overview { isEditing = false }
        self.page = page
        news.removeAll { $0.action == page.action }
    }
    func open(_ report: Report) { go(report.action.page); reopened = report }

    // MARK: live metrics

    func start() {
        guard hasMole, stream == nil else { return }
        // Left over if Dustpaw was killed during a clean.
        if !isRunning { Shield().lower() }
        isPaused = false
        streamError = nil
        stream = Task {
            do {
                var lines = 0
                for try await line in Mole.lines(["status", "--watch", "--interval", "2s"]) {
                    lines += 1
                    await take(try Snapshot.decode(line), isFirst: lines == 1)
                }
                if !Task.isCancelled { streamError = "" }
            } catch {
                if !Task.isCancelled { streamError = error.localizedDescription }
            }
            if !Task.isCancelled { stream = nil }
        }
        Task { await loadHistory() }
    }

    /// One line of Mole, and what macOS adds to it.
    func take(_ s: Snapshot, isFirst: Bool = false) async {
        // After a pause, what is on screen says more than a first line.
        if isFirst, isComplete { return }
        await sense()
        snapshot = s
        isComplete = !isFirst
        cpu = (cpu + [s.cpu.usage]).suffix(60)
        memory = (memory + [s.memory.usedPercent]).suffix(60)
        down = (down + [s.network?.reduce(0) { $0 + $1.rxRateMbs } ?? 0]).suffix(60)
        up = (up + [s.network?.reduce(0) { $0 + $1.txRateMbs } ?? 0]).suffix(60)
        read = (read + [s.diskIo?.readRate ?? 0]).suffix(60)
        write = (write + [s.diskIo?.writeRate ?? 0]).suffix(60)
    }

    func togglePause() {
        guard !isPaused else { return start() }
        stream?.cancel()
        stream = nil
        isPaused = true
    }

    @discardableResult
    private func loadHistory() async -> History? {
        guard let json = try? await Mole.output(["history", "--json", "--limit", "200"]), let new = try? History.decode(json) else { return nil }
        history = new.sessions
        return new
    }

    // MARK: the board

    private var hasBattery: Bool { snapshot?.batteries?.isEmpty == false || (!isComplete && snapshot?.hardware.model.hasPrefix("MacBook") == true) }

    /// A widget this Mac can fill.
    func canShow(_ widget: WidgetKind) -> Bool {
        switch widget {
        case .battery: hasBattery
        case .age: hasBattery && (!isComplete || snapshot?.batteries?.first?.cycleCount != nil)
        case .disk, .category: snapshot?.disk != nil
        case .diskActivity: snapshot?.diskIo != nil
        case .uptime: snapshot?.uptime?.isEmpty == false
        default: !silent.contains(widget)
        }
    }

    private var wholeBoard: Board { ownBoard ?? .standard(hasBattery: hasBattery) }
    /// What is on screen.
    var board: Board { Board(tiles: wholeBoard.tiles.filter { canShow($0.widget) }) }
    var library: [WidgetKind] { WidgetKind.allCases.filter { canShow($0) && board.rank(of: $0) == nil } }
    var isStandard: Bool { board == Board(tiles: Board.standard(hasBattery: hasBattery).tiles.filter { canShow($0.widget) }) }

    func arrange(_ new: Board) {
        var whole = new
        // The ones this Mac cannot fill today keep their rank, as long as nothing took their room.
        for (rank, tile) in wholeBoard.tiles.enumerated() where !canShow(tile.widget) { whole.tiles.insert(tile, at: min(rank, whole.tiles.count)) }
        saveBoard(whole.fits ? whole : new)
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

    /// Asks macOS only for what is on the board, or in the open library.
    private func sense() async {
        let all: Set<WidgetKind> = [.temperature, .graphics, .appMemory]
        let wanted = isEditing || snapshot == nil ? all : all.intersection(wholeBoard.tiles.map(\.widget))
        let new = wanted.isEmpty ? .init() : await Task.detached(priority: .utility) { [sensors] in sensors(wanted) }.value
        silent.subtract(wanted)
        if new.heat == nil { silent.formUnion(wanted.intersection([.temperature])) }
        if new.graphics == nil { silent.formUnion(wanted.intersection([.graphics])) }
        heat = new.heat.map { (heat + [$0]).suffix(60) } ?? []
        graphics = new.graphics.map { (graphics + [$0]).suffix(60) } ?? []
        apps = new.apps
    }

    // MARK: actions

    func preview(_ action: Action) {
        guard !isRunning else { return }
        next = nil
        go(action.page)
        launch(scan(action))
    }
    /// Both scans in a row. Neither changes anything.
    func checkup() {
        guard !isRunning else { return }
        go(.overview)
        news = []
        next = .optimize
        launch(scan(.clean))
    }
    private func scan(_ action: Action) -> Run { Run(action: action, isPreview: true, expectedSections: reports.last { $0.action == action }?.sections) }

    /// Keeps the report, and announces it when its page is closed. Returns what is left of a checkup.
    @discardableResult
    func finish(_ report: Report) -> Action? {
        reports = (reports + [report]).suffix(20)
        save()
        if report.action == .clean, report.isPreview { selection = Self.safest(report) }
        if reopened?.action == report.action { reopened = nil }
        run = nil
        if page != report.action.page { news.append(report) }
        defer { next = nil }
        return next
    }

    /// The last preview, as long as it can be trusted: under an hour old, and nothing was applied since.
    func pending(_ action: Action) -> Report? {
        guard let last = reports.last(where: { $0.action == action }), last.id != applied, last.canApply, last.date > .now - 3600 else { return nil }
        return last
    }

    /// Only reachable once that preview is on screen and the user confirmed.
    func apply() {
        guard let report, report.id == pending(report.action)?.id else { return }
        let kept = report.choices.filter { !selection.contains($0.kind) }
        guard kept.isEmpty || kept.count < report.choices.count else { return }
        applied = report.id
        launch(Run(action: report.action, isPreview: false, expectedSections: report.sections), from: report, keeping: kept)
    }

    func cancel() {
        next = nil
        work?.cancel()
        work = nil
        run = nil
        failure = nil
        Task { await loadHistory() }
    }

    func report(for session: History.Session) -> Report? {
        guard let ended = session.ended else { return nil }
        return reports.last { $0.action == session.action && $0.isPreview == session.isPreview && abs($0.date.timeIntervalSince(ended)) < 15 }
    }

    /// Sets up Mole's protection list so that it cleans `selection` only. Throws rather than clean too much.
    private func protect(_ report: Report) async throws -> Shield {
        guard let path = report.listPath, let list = try? String(contentsOfFile: path, encoding: .utf8),
              let paths = report.protections(keepingAllBut: selection, list: list), !paths.contains("/") else { throw Shield.Failure() }
        let shield = Shield(folder: URL(fileURLWithPath: path).deletingLastPathComponent())
        do { try await shield.raise(paths) } catch { throw Shield.Failure() }
        return shield
    }

    private func launch(_ new: Run, from preview: Report? = nil, keeping kept: [Report.Block] = []) {
        guard !isRunning else { return }
        failure = nil
        run = new
        news.removeAll { $0.action == new.action }
        let promised = preview?.listPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }.map { Item.preview($0).filter { selection.contains($0.kind) } } ?? []
        work = Task {
            var stop: String?
            do {
                var shield: Shield?
                if let preview, !kept.isEmpty { shield = try await protect(preview) }
                if Task.isCancelled { shield?.lower(); return }
                for try await line in Mole.lines([new.action.rawValue] + (new.isPreview ? ["--dry-run"] : []), adding: (shield == nil ? [:] : Shield.environment).merging(new.isPreview ? [:] : Mole.patience) { $1 }, onExit: { [shield] in shield?.lower() }) {
                    if Task.isCancelled { return }
                    run?.ingest(line)
                }
            } catch { stop = error.localizedDescription }
            if Task.isCancelled { return }
            // Mole also exits with an error when a single task failed: its summary tells us it went to the end.
            guard let done = run, done.isComplete else { next = nil; return failure = stop ?? "Mole stopped before the end." }
            let log = await loadHistory()?.logs?.operations
            var items: [Item] = [], left: [(item: Item, reason: String)] = []
            if done.action == .clean, let path = done.isPreview ? done.listPath : log, let text = try? String(contentsOfFile: path, encoding: .utf8) {
                items = done.isPreview ? Item.preview(text) : Item.removed(text, since: done.started)
                if !done.isPreview { left = Item.left(text, since: done.started, of: promised) }
            }
            if Task.isCancelled { return }
            if let next = finish(Report(done, items: items, left: left, kept: kept)) { launch(scan(next)) }
        }
    }

    private func save() {
        // Only the history's details are at stake: a full disk must not stop the app.
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(reports).write(to: file, options: .atomic)
    }

    // MARK: mood

    var issues: [Issue] { snapshot.map(Issue.all) ?? [] }

    var mood: Mood {
        if let run, isRunning || page == .overview || run.action == page.action {
            if let failure { return Mood(level: .critical, act: .failed, title: "Something went wrong.", detail: failure) }
            let title = switch (run.action, run.isPreview) {
            case (.clean, true): "Scanning your caches."
            case (.optimize, true): "Checking your system."
            case (.clean, false): "Cleaning up."
            case (.optimize, false): "Tuning things up."
            }
            return Mood(level: .busy, act: .busy, title: title, detail: !run.isPreview ? "Keep Dustpaw open until it’s done." : run.action == .clean ? "This takes 1 to 4 minutes." : "")
        }
        if page == .overview, let announcement { return announcement }
        if let action = page.action {
            if let report { return mood(of: report) }
            return action == .clean
                ? Mood(level: .good, act: .clean, title: "Free up some space.", detail: "Caches, logs and leftovers from deleted apps.")
                : Mood(level: .good, act: .clean, title: "Fix small macOS problems.", detail: "Blank icons, broken settings, slow search.")
        }
        if isPaused { return Mood(level: .asleep, act: .asleep, title: "Taking a nap.", detail: "Monitoring is paused.") }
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
        let isNew = report.date > .now - 60
        let old = "Report from \(day(report.date))."
        switch (report.action, report.isPreview) {
        case (.clean, true):
            guard let total = report.total else { return Mood(level: .good, act: .clean, title: "All clean.", detail: "There’s nothing to delete.") }
            guard isPending else { return Mood(level: .asleep, act: .clean, title: "\(total) to free up.", detail: "\(old) Scan again to clean.") }
            let effect = report.block(.notice)?.bytes ?? 0
            return Mood(level: .busy, act: .asking, title: "\(total) to free up.",
                        detail: effect < 1e6 ? "All of it is safe to delete." : "\(bytes(report.block(.safe)?.bytes ?? 0)) safe to delete, \(bytes(effect)) with a side effect.")
        case (.optimize, true):
            guard report.count > 0 else { return Mood(level: .good, act: .clean, title: "Everything’s in order.", detail: "Nothing to fix.") }
            let title = report.count == 1 ? "1 thing to improve." : "\(report.count) things to improve."
            return isPending ? Mood(level: .busy, act: .asking, title: title, detail: "")
                : Mood(level: .asleep, act: .clean, title: title, detail: "\(old) Check again to apply them.")
        case (.clean, false) where report.block(.left) != nil:
            return Mood(level: .warning, act: .worried, title: report.total.map { "\($0) freed, but some files are left." } ?? "Not everything was deleted.", detail: isNew ? "See why below." : old)
        case (.clean, false):
            let free = snapshot?.disk.map { "You now have \(bytes($0.total - $0.used)) free." } ?? ""
            return Mood(level: .good, act: isNew ? .cheering : .clean, title: report.total.map { "\($0) freed." } ?? "There was nothing to delete.", detail: isNew ? free : old)
        case (.optimize, false):
            return Mood(level: .good, act: isNew ? .cheering : .clean, title: "All tuned up.", detail: (report.count == 1 ? "1 improvement made." : "\(report.count) improvements made.") + (isNew ? "" : " \(old)"))
        }
    }
}

func day(_ date: Date) -> String { date.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "en_US"))) }

/// Disks count in powers of 1000, memory in powers of 1024 (a 16 GB Mac must read 16 GB).
func bytes(_ value: Double, _ style: ByteCountFormatStyle.Style = .file) -> String {
    // Never broken over two lines, and the same space as in Mole's own figures.
    Int64(value).formatted(.byteCount(style: style).locale(Locale(identifier: "en_US"))).replacing(/\s/, with: "\u{00A0}")
}

/// Mole's section titles in plain words; an unknown one stays as Mole wrote it.
func label(section: String) -> String { sectionLabels[section] ?? Report.tasks[section]?.name ?? section }
private let sectionLabels = [
    "User essentials": "Caches and logs", "App caches": "macOS caches", "Browsers": "Browsers", "Cloud & Office": "Cloud and office",
    "Developer tools": "Developer tools", "Apps & utilities": "Apps", "Virtualization": "Virtual machines", "Application Support": "App data",
    "App leftovers": "Deleted app leftovers", "Apple Silicon updates": "Apple updates", "Device backups & firmware": "iPhone updates",
    "Time Machine": "Time Machine", "Large files": "Large files", "Project artifacts": "Compiled projects",
]
