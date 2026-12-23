import SwiftUI

/// The lists of the AI pages. In memory only, gone when Dustpaw quits.
@MainActor @Observable
final class AIModel {
    /// Nil until the first reading ends.
    private(set) var conversations: [Conversation]?
    private(set) var unreadable: [Tool] = []
    private(set) var repos: [Repo]?
    private(set) var refused: [HomeScan.Refusal] = []
    /// They arrive one repo after the other.
    private(set) var sizes: [Repo.ID: Int] = [:]

    let home: URL
    private var wanted: Page?
    private var reading: Task<Void, Never>?
    private var read: [Page: Date] = [:]

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    /// Reads what a page shows, unless it did in the last five minutes. One reading at a time: leaving the page does not stop it.
    func open(_ page: Page) {
        wanted = page
        guard reading == nil else { return }
        reading = Task {
            while let page = wanted { wanted = nil; await refresh(page) }
            reading = nil
        }
    }
    /// After a file has gone.
    func reload(_ page: Page) { read[page] = nil; open(page) }

    /// Back from another app: something may be gone, a folder may be allowed.
    func comeBack(to page: Page) {
        forgetMissing()
        let isAllowed = refused.contains { (try? FileManager.default.contentsOfDirectory(atPath: $0.path)) != nil }
        if isAllowed { reload(page) } else { open(page) }
    }

    /// Puts the lists back as they are now. A list read in the meantime stays.
    func keep() -> () -> Void {
        { [conversations, repos] in
            self.conversations = conversations ?? self.conversations
            self.repos = repos ?? self.repos
            self.read[.repos] = nil
            self.forgetMissing()
        }
    }

    func forgetMissing() {
        let count = conversations?.count
        conversations?.removeAll { !FileManager.default.fileExists(atPath: $0.file.path) }
        repos?.removeAll { !FileManager.default.fileExists(atPath: $0.folder.path) }
        // Each repo says how many it has.
        if conversations?.count != count { read[.repos] = nil }
    }

    private func refresh(_ page: Page) async {
        guard Date().timeIntervalSince(read[page] ?? .distantPast) > 300 else { return }
        let home = home, list = await Task.detached { Conversations(home: home).all() }.value
        (conversations, unreadable) = (list.found, list.unreadable)
        read[.conversations] = Date()
        guard page == .repos else { return }
        let result = await Task.detached { await Repos(home: home).all(list.found) }.value
        (repos, refused) = (result.found, result.refused)
        read[.repos] = Date()
        for repo in result.found { sizes[repo.id] = await Task.detached { HomeScan.weight(of: repo.folder) }.value }
    }
}
