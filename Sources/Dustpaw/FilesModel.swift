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
    private var isWeighing = false

    let home: URL
    private var copiesDate: Date?
    private var work: Task<Void, Never>?

    private let weigher: @Sendable (URL) async -> Storage

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, weigher: @escaping @Sendable (URL) async -> Storage = Storage.read) {
        self.home = home
        self.weigher = weigher
    }

    /// Called when a page opens. One reading at a time, and only when the last one is over 5 minutes old.
    func open(_ page: Page) {
        let home = home, before = work
        if page == .apps {
            Task { apps = await Task.detached { HomeScan.apps(in: [URL(fileURLWithPath: "/Applications"), home.appending(path: "Applications")]) }.value }
            return
        }
        work = Task {
            await before?.value
            if scan.map({ $0.date < .now - 300 }) ?? true {
                seen = 0
                scan = await Task.detached(priority: .userInitiated) { HomeScan.read(home) { n in Task { @MainActor in self.seen = n } } }.value
            }
            guard page == .duplicates, let scan, copiesDate != scan.date else { return }
            copies = await Task.detached(priority: .userInitiated) { HomeScan.copies(in: scan.items) { n in Task { @MainActor in self.compared = n } } }.value
            copiesDate = scan.date
        }
    }

    /// Reading the Desktop, Documents and Downloads makes macOS ask: `isWhole` only once the user has put that widget on the board.
    func weigh(isWhole: Bool) async {
        if isWhole { open(.large) }
        guard !isWeighing, storage.map({ $0.date < .now - 300 }) ?? true else { return }
        isWeighing = true
        storage = await Task.detached(priority: .utility) { [home, weigher] in await weigher(home) }.value
        isWeighing = false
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
