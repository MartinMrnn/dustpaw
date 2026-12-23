import SwiftUI

/// The lists of the AI pages. In memory only, gone when Dustpaw quits.
@MainActor @Observable
final class AIModel {
    /// Nil until the first reading ends.
    private(set) var conversations: [Conversation]?
    private(set) var unreadable: [Tool] = []
    private(set) var gear: [Gear]?
    /// Settings of a tool that were not understood.
    private(set) var unclear: [URL] = []
    private(set) var programs: [Program]?
    private(set) var repos: [Repo]?
    private(set) var refused: [HomeScan.Refusal] = []
    /// Of the projects and the command line tools, by their path. They arrive one after the other.
    private(set) var sizes: [String: Int] = [:]

    let home: URL, root: URL
    private var wanted: Page?
    private var reading: Task<Void, Never>?
    private var read: [Page: Date] = [:]

    /// `root` is where tools are installed outside of the home folder.
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, root: URL = URL(fileURLWithPath: "/")) { (self.home, self.root) = (home, root) }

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
        { [gear, programs, conversations, repos] in
            self.gear = gear ?? self.gear
            self.programs = programs ?? self.programs
            self.conversations = conversations ?? self.conversations
            self.repos = repos ?? self.repos
            self.read[.repos] = nil
            self.forgetMissing()
        }
    }

    func forgetMissing() {
        gear?.removeAll { !$0.file.isThere }
        programs?.removeAll { !$0.file.isThere }
        let count = conversations?.count
        conversations?.removeAll { !FileManager.default.fileExists(atPath: $0.file.path) }
        repos?.removeAll { !FileManager.default.fileExists(atPath: $0.folder.path) }
        // Each repo says how many it has.
        if conversations?.count != count { read[.repos] = nil }
    }

    private func refresh(_ page: Page) async {
        guard Date().timeIntervalSince(read[page] ?? .distantPast) > 300 else { return }
        guard page != .programs else { return await readPrograms() }
        let home = home, own = page == .toolbox ? await Task.detached { Toolbox(home: home).own() }.value : .init()
        // The projects take longer, and macOS may ask first: what is known already shows.
        if gear == nil, !own.gear.isEmpty { gear = own.gear }
        let list = await Task.detached { Conversations(home: home).all() }.value
        (conversations, unreadable) = (list.found, list.unreadable)
        read[.conversations] = Date()
        if page == .toolbox {
            let result = await Task.detached {
                let projects = Repos(home: home).folders(list.found)
                return (found: own + Toolbox(home: home).projects(projects.found, besides: own), refused: projects.refused)
            }.value
            (gear, unclear, refused) = (result.found.gear, result.found.unreadable, result.refused)
            read[.toolbox] = Date()
            // Something may have left meanwhile.
            forgetMissing()
        }
        guard page == .repos else { return }
        let result = await Task.detached { await Repos(home: home).all(list.found) }.value
        (repos, refused) = (result.found, result.refused)
        read[.repos] = Date()
        for repo in result.found { sizes[repo.id] = await Task.detached { HomeScan.weight(of: repo.folder) }.value }
    }

    private func readPrograms() async {
        let home = home, root = root
        let found = await Task.detached { Programs(home: home, root: root).all(Toolbox(home: home).own().gear) }.value
        programs = found
        read[.programs] = Date()
        for one in found where !one.weighed.isEmpty { sizes[one.id] = await Task.detached { one.weighed.reduce(0) { $0 + HomeScan.weight(of: $1) } }.value }
    }
}
