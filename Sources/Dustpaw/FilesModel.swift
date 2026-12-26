import Foundation
import Observation

/// What the Files page shows, kept until the app quits.
@MainActor @Observable
final class FilesModel {
    /// Nil until the first reading is over.
    var scan: HomeScan? { didSet { draw() } }
    /// The files that are there more than once. Nil until someone asks.
    var copies: [[FileItem]]? { didSet { draw() } }
    var apps: [AppItem]? { didSet { draw() } }
    /// How the page is cut.
    enum Cut: String, CaseIterable { case kind = "Type", place = "Location", twice = "Duplicates" }
    var cut = Cut.kind { didSet { if cut != oldValue, lens != (cut == .twice ? .twice : .year) { lens = cut == .twice ? .twice : .year } } }
    /// What the page has in blue.
    private(set) var lens = FileBlocks.Lens.year { didSet { draw(); if lens == .twice { read(olderThan: 3600) } } }
    /// The page itself. It changes only when something on it does.
    private(set) var blocks: Block?
    /// What they have in blue: they come a little after the choice.
    private(set) var drawn = FileBlocks.Lens.year
    @ObservationIgnored private var drawing: Task<Void, Never>?
    private(set) var isReading = false
    private(set) var isComparing = false
    /// Files seen by the reading going on.
    private(set) var seen = 0
    /// Files being compared to find the copies.
    private(set) var compared = 0
    /// For the widgets of the Overview.
    private(set) var storage: Storage?
    private var weighing: Task<Void, Never>?
    /// The user asked once for something that reads the home folder. Before that, macOS would ask for access out of nowhere.
    private(set) var isAllowed: Bool { didSet { defaults.set(isAllowed, forKey: "readsFiles") } }

    let home: URL
    /// The last reading, so that the pages open at once. Nil in tests.
    private let file: URL?
    private let places: [Place]
    /// Where apps are.
    private let folders: [URL]
    private(set) var hidden: Hidden?
    private var hiding: Task<Void, Never>?
    private let defaults: UserDefaults
    @ObservationIgnored private var copiesDate: Date?
    @ObservationIgnored private var work: Task<Void, Never>?

    private let weigher: @Sendable (URL, Bool) async -> Storage

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, places: [Place] = [], apps folders: [URL] = [], file: URL? = nil, defaults: UserDefaults = .standard, weigher: @escaping @Sendable (URL, Bool) async -> Storage = Storage.read) {
        (self.home, self.places, self.folders, self.file) = (home, places, folders, file)
        self.defaults = defaults
        // Up to 1.7, putting "Disk by category" on the board was the only way to have it. Written once: that widget is now on the first board.
        if defaults.object(forKey: "readsFiles") == nil {
            defaults.set(defaults.stringArray(forKey: "widgets")?.contains { $0.hasPrefix("category ") } ?? false, forKey: "readsFiles")
        }
        isAllowed = defaults.bool(forKey: "readsFiles")
        self.weigher = weigher
    }

    /// Not now: until a page needs it.
    func leaveAlone() { isAllowed = false }

    /// Called when the page opens. The last reading is shown at once, and read again in silence once it is an hour old.
    func open() {
        readApps()
        read(olderThan: 3600)
    }
    func readAgain() { readApps(); read(olderThan: 0) }
    private func readApps() { Task { apps = await Task.detached { [folders] in HomeScan.apps(in: folders) }.value } }

    /// One reading at a time.
    func read(olderThan age: Double = 300) {
        let home = home, before = work
        isAllowed = true
        work = Task {
            await before?.value
            if scan == nil, let file, let last = await Task.detached(operation: { Reading(file) }).value {
                (scan, hidden) = (last.scan, last.hidden)
                if apps == nil { apps = last.apps }
            }
            if scan.map({ $0.date < .now - age }) ?? true {
                (seen, isReading) = (0, true)
                // Someone waits for the first one only, and sees its blocks grow.
                let isFirst = scan == nil
                scan = await Task.detached(priority: isFirst ? .userInitiated : .utility) {
                    var last = Date.now
                    return HomeScan.read(home) { seen, items in
                        guard last.timeIntervalSinceNow < -0.3 else { return }
                        last = .now
                        let early = isFirst ? FileBlocks.tree(items, apps: [], home: home, now: .distantPast) : nil
                        Task { @MainActor in self.seen = seen; if let early, self.scan == nil { self.blocks = early } }
                    }
                }.value
                isReading = false
                readHidden()
            }
            guard lens == .twice, let scan, copiesDate != scan.date else { return }
            (compared, isComparing) = (0, true)
            copies = await Task.detached(priority: .userInitiated) { HomeScan.copies(in: scan.items) { n in Task { @MainActor in self.compared = n } } }.value
            (copiesDate, isComparing) = (scan.date, false)
        }
    }

    /// Cuts the page into blocks, away from the main thread. A page that would look the same is left alone.
    private func draw() {
        drawing?.cancel()
        drawing = Task {
            // Several lists may change in one go: only the last call is left.
            guard !Task.isCancelled, let scan else { return }
            let new = await Task.detached(priority: .userInitiated) { [apps, copies, lens, home] in
                FileBlocks.tree(scan.items, projects: Set(scan.pieces.filter { $0.kind == .project }.map(\.path)), apps: apps ?? [],
                                twice: lens == .twice ? Set((copies ?? []).flatMap { $0.dropFirst().map(\.path) }) : nil, home: home)
            }.value
            guard !Task.isCancelled else { return }
            if new != blocks { blocks = new }
            if drawn != lens { drawn = lens }
        }
    }

    /// Half of the Mac's files: once an hour is enough, and no page waits for them.
    private func readHidden() {
        let before = hiding, places = places, file = file
        hiding = Task {
            await before?.value
            if hidden.map({ $0.date < .now - 3600 }) ?? true { hidden = await Task.detached(priority: .utility) { Hidden(pieces: places.flatMap { $0.read() }) }.value }
            guard let file, let scan else { return }
            await Task.detached(priority: .utility) { [hidden, apps] in
                // The next opening is all that is at stake: a full disk must not stop the app.
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(Reading(scan: scan, hidden: hidden, apps: apps)).write(to: file, options: .atomic)
            }.value
        }
    }

    /// `isWhole` reads the home folder too: only once it is allowed.
    func weigh(isWhole: Bool) async {
        if isWhole { read() }
        await weighing?.value
        guard storage.map({ $0.date < .now - 300 || isWhole && !$0.isWhole }) ?? true else { return }
        let task = Task { storage = await Task.detached(priority: .utility) { [home, weigher] in await weigher(home, isWhole) }.value }
        weighing = task
        await task.value
    }

    /// The folders macOS asks about.
    nonisolated static func asked(in home: URL) -> [String] { ["Desktop", "Documents", "Downloads"].map { home.appending(path: $0).path } }

    /// Back from the Finder or from Settings: some files may be gone, a folder may be allowed.
    func comeBack() {
        forgetMissing()
        let blocked = scan?.refused.map(\.path).filter(Self.asked(in: home).contains) ?? []
        if blocked.contains(where: { (try? FileManager.default.contentsOfDirectory(atPath: $0)) != nil }) { read(olderThan: 0) }
    }

    /// Puts the lists back as they are now. A list read in the meantime stays.
    func keep() -> () -> Void {
        { [scan, copies, apps] in
            self.scan = scan ?? self.scan
            self.apps = apps ?? self.apps
            self.copies = copies ?? self.copies
            if copies == nil { self.copiesDate = nil }
        }
    }

    /// Looks for what is gone, away from the main thread: there may be thousands of files.
    func forgetMissing() {
        let paths = (scan?.items.map(\.path) ?? []) + (scan?.pieces.map(\.path) ?? []) + (apps?.map(\.path) ?? [])
        Task {
            let gone = await Task.detached { paths.filter { !FileManager.default.fileExists(atPath: $0) } }.value
            if !gone.isEmpty { forget(gone) }
        }
    }
    /// What just left, with all it held.
    func forget(_ gone: [String]) {
        let exact = Set(gone), folders = gone.map { $0 + "/" }
        func isGone(_ path: String) -> Bool { exact.contains(path) || (folders.count < 50 && folders.contains(where: path.hasPrefix)) }
        // Each change draws the page again: only when there is one.
        if var new = scan {
            new.items.removeAll { isGone($0.path) }; new.pieces.removeAll { isGone($0.path) }
            if new.items.count != scan?.items.count || new.pieces.count != scan?.pieces.count { scan = new }
        }
        if let new = copies?.map({ $0.filter { !isGone($0.path) } }).filter({ $0.count > 1 }), new != copies { copies = new }
        if let new = apps?.filter({ !isGone($0.path) }), new != apps { apps = new }
    }
}

/// What the last reading found, kept on this Mac.
private struct Reading: Codable {
    var scan: HomeScan
    var hidden: Hidden?
    var apps: [AppItem]?

    init(scan: HomeScan, hidden: Hidden?, apps: [AppItem]?) { (self.scan, self.hidden, self.apps) = (scan, hidden, apps) }
    init?(_ file: URL) {
        guard let data = try? Data(contentsOf: file), let last = try? JSONDecoder().decode(Reading.self, from: data) else { return nil }
        self = last
        // Thousands of them: never on the main thread.
        func isThere(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }
        scan.items = scan.items.filter { isThere($0.path) }
        scan.pieces = scan.pieces.filter { isThere($0.path) }
        if let pieces = hidden?.pieces { hidden?.pieces = pieces.filter { isThere($0.path) } }
        apps = apps?.filter { isThere($0.path) }
    }
}
