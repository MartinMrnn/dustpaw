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

    let home: URL
    private var copiesDate: Date?
    private var work: Task<Void, Never>?

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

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

    func forgetMissing() {
        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }
        scan?.large.removeAll { !exists($0.path) }
        scan?.old.removeAll { !exists($0.path) }
        copies = copies?.map { $0.filter { exists($0.path) } }.filter { $0.count > 1 }
        apps?.removeAll { !exists($0.path) }
    }
}
