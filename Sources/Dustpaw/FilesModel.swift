import Foundation
import Observation

/// The lists behind the Files pages, kept until the app quits.
@MainActor @Observable
final class FilesModel {
    /// Nil until the first reading is over.
    var scan: HomeScan?
    var copies: [[FileItem]]?
    var apps: [AppItem]?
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
    private(set) var hidden: Hidden?
    private var hiding: Task<Void, Never>?
    private let defaults: UserDefaults
    private var copiesDate: Date?
    private var work: Task<Void, Never>?

    private let weigher: @Sendable (URL, Bool) async -> Storage

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, places: [Place] = [], file: URL? = nil, defaults: UserDefaults = .standard, weigher: @escaping @Sendable (URL, Bool) async -> Storage = Storage.read) {
        (self.home, self.places, self.file) = (home, places, file)
        self.defaults = defaults
        // Up to 1.7, putting "Disk by category" on the board was the only way to have it. Written once: that widget is now on the first board.
        if defaults.object(forKey: "readsFiles") == nil {
            defaults.set(defaults.stringArray(forKey: "widgets")?.contains { $0.hasPrefix("category ") } ?? false, forKey: "readsFiles")
        }
        isAllowed = defaults.bool(forKey: "readsFiles")
        self.weigher = weigher
    }

    /// Called when a page opens. One reading at a time, and only when the last one is over 5 minutes old.
    func open(_ page: Page) {
        let home = home, before = work
        if page == .apps {
            Task { apps = await Task.detached { HomeScan.apps(in: [URL(fileURLWithPath: "/Applications"), home.appending(path: "Applications")]) }.value }
            return
        }
        isAllowed = true
        work = Task {
            await before?.value
            if scan == nil, let file {
                let last = await Task.detached { Reading(file) }.value
                (scan, hidden) = (last?.scan, last?.hidden)
                forgetMissing()
            }
            if scan.map({ $0.date < .now - 300 }) ?? true {
                seen = 0
                // Someone waits for the first one only.
                let priority: TaskPriority = scan == nil ? .userInitiated : .utility
                scan = await Task.detached(priority: priority) { HomeScan.read(home) { n in Task { @MainActor in self.seen = n } } }.value
                readHidden()
            }
            guard page == .duplicates, let scan, copiesDate != scan.date else { return }
            copies = await Task.detached(priority: .userInitiated) { HomeScan.copies(in: scan.items) { n in Task { @MainActor in self.compared = n } } }.value
            copiesDate = scan.date
        }
    }

    /// Half of the Mac's files: once an hour is enough, and no page waits for them.
    private func readHidden() {
        let before = hiding, places = places, file = file
        hiding = Task {
            await before?.value
            if hidden.map({ $0.date < .now - 3600 }) ?? true { hidden = await Task.detached(priority: .utility) { Hidden(pieces: places.flatMap { $0.read() }) }.value }
            guard let file, let scan else { return }
            await Task.detached(priority: .utility) { [hidden] in
                // The next opening is all that is at stake: a full disk must not stop the app.
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(Reading(scan: scan, hidden: hidden)).write(to: file, options: .atomic)
            }.value
        }
    }

    /// `isWhole` reads the home folder too: only once it is allowed.
    func weigh(isWhole: Bool) async {
        if isWhole { open(.large) }
        await weighing?.value
        guard storage.map({ $0.date < .now - 300 || isWhole && !$0.isWhole }) ?? true else { return }
        let task = Task { storage = await Task.detached(priority: .utility) { [home, weigher] in await weigher(home, isWhole) }.value }
        weighing = task
        await task.value
    }

    /// The folders macOS asks about.
    nonisolated static func asked(in home: URL) -> [String] { ["Desktop", "Documents", "Downloads"].map { home.appending(path: $0).path } }

    /// Back from the Finder or from Settings: some files may be gone, a folder may be allowed.
    func comeBack(to page: Page) {
        forgetMissing()
        let blocked = scan?.refused.map(\.path).filter(Self.asked(in: home).contains) ?? []
        guard blocked.contains(where: { (try? FileManager.default.contentsOfDirectory(atPath: $0)) != nil }) else { return }
        scan?.date = .distantPast
        open(page)
    }

    /// A copy is not what it was.
    func compareAgain() { scan?.date = .distantPast; open(.duplicates) }

    /// Puts the lists back as they are now. A list read in the meantime stays.
    func keep() -> () -> Void {
        { [scan, copies, apps] in
            self.scan = scan ?? self.scan
            self.apps = apps ?? self.apps
            self.copies = copies ?? self.copies
            if copies == nil { self.copiesDate = nil }
            self.forgetMissing()
        }
    }

    func forgetMissing() {
        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }
        scan?.large.removeAll { !exists($0.path) }
        scan?.old.removeAll { !exists($0.path) }
        copies = copies?.map { $0.filter { exists($0.path) } }.filter { $0.count > 1 }
        apps?.removeAll { !exists($0.path) }
    }
}

/// What the last reading found, kept on this Mac.
private struct Reading: Codable {
    var scan: HomeScan
    var hidden: Hidden?

    init(scan: HomeScan, hidden: Hidden?) { (self.scan, self.hidden) = (scan, hidden) }
    init?(_ file: URL) {
        guard let data = try? Data(contentsOf: file), let last = try? JSONDecoder().decode(Reading.self, from: data) else { return nil }
        self = last
        // Thousands of them: never on the main thread.
        func isThere(_ piece: Piece) -> Bool { FileManager.default.fileExists(atPath: piece.path) }
        scan.pieces = scan.pieces.filter(isThere)
        if let pieces = hidden?.pieces { hidden?.pieces = pieces.filter(isThere) }
    }
}
