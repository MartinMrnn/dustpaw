import SwiftUI

/// What the AI tools and the projects hold. In memory only, gone when Dustpaw quits.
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
    /// Projects, copies, build files and temporary folders, with what can go. Nil until the home folder has been read.
    private(set) var leftovers: [Leftover]?
    /// Of the projects and the command line tools, by their path.
    private(set) var sizes: [String: Int] = [:]

    var lens = DevBlocks.Lens.family { didSet { draw() } }
    /// The page itself.
    private(set) var blocks: Block?
    /// What each thing could be updated to, when someone asked.
    var newest: [String: Newest] = [:] { didSet { draw() } }
    /// Nil until everything has been read once.
    private(set) var date: Date?
    private(set) var isReading = false

    let home: URL, root: URL
    let disk: () -> Disk?
    var starter: Starter { Starter(home: home.resolvingSymlinksInPath(), root: root) }
    @ObservationIgnored private var owners: [String: Owner] = [:]
    @ObservationIgnored private var traces = Traces()
    /// Found by the reading of the Files page, that weighs them too.
    @ObservationIgnored private var pieces: [Piece]?
    @ObservationIgnored private var isJudged = false
    @ObservationIgnored private var read = Date.distantPast
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// What may count on a language. Nil until the home folder has been read: before that, one could look unused.
    @ObservationIgnored private var users: Programs.Users?

    /// `root` is where tools are installed outside of the home folder.
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, root: URL = URL(fileURLWithPath: "/"), disk: (() -> Disk?)? = nil) { (self.home, self.root, self.disk) = (home, root, disk ?? { Disk(home) }) }

    /// Reads all there is, unless it did in the last five minutes. One reading at a time: leaving the page does not stop it.
    func open(_ pieces: [Piece]? = nil) {
        if let pieces { (self.pieces, isJudged) = (pieces, false) }
        guard !isReading else { return }
        isReading = true
        // A cleanup may have moved some of it to the Trash.
        forgetMissing()
        reading = Task { while await refresh() {}; isReading = false }
    }
    /// What the tools left behind, for a scan of Clean. Projects are only looked for once the home folder may be read: macOS would ask.
    func leftovers(in pieces: [Piece], isWhole: Bool) async -> [Leftover] {
        guard isWhole else {
            let judge = await judge()
            return await Task.detached { await judge.all([], pieces, Traces()) }.value
        }
        open(pieces)
        await reading?.value
        return leftovers ?? []
    }
    func reload() { read = .distantPast; open() }

    /// Back from another app: something may be gone, a folder may be allowed.
    func comeBack() {
        forgetMissing()
        if refused.contains(where: { (try? FileManager.default.contentsOfDirectory(atPath: $0.path)) != nil }) { reload() } else { open() }
    }

    /// Puts the lists back as they are now. A list read in the meantime stays.
    func keep() -> () -> Void {
        { [gear, programs, conversations, repos, leftovers] in
            self.gear = gear ?? self.gear
            self.programs = programs ?? self.programs
            self.conversations = conversations ?? self.conversations
            self.repos = repos ?? self.repos
            self.leftovers = leftovers ?? self.leftovers
            self.forgetMissing()
        }
    }
    func forgetMissing() {
        gear?.removeAll { !$0.file.isThere }
        programs?.removeAll { !$0.file.isThere }
        conversations?.removeAll { !FileManager.default.fileExists(atPath: $0.file.path) }
        repos?.removeAll { !FileManager.default.fileExists(atPath: $0.folder.path) }
        leftovers?.removeAll { !FileManager.default.fileExists(atPath: $0.path) }
        draw()
    }
    /// Their folder may still hold what stays.
    func forget(_ gone: [Leftover]) {
        let ids = Set(gone.map(\.id))
        leftovers?.removeAll { ids.contains($0.id) }
        repos?.removeAll { ids.contains($0.id) }
        draw()
    }

    /// An installer changed something: the tools as they are now, at once. Then all the rest: one may no longer be needed.
    func renew() async {
        let home = home, root = root, old = gear ?? [], users = users
        let (gear, programs) = await Task.detached { let own = Toolbox(home: home).own().gear, programs = Programs(home: home, root: root); return (own, programs.all(own) + (users.map { programs.languages(own, for: $0) } ?? [])) }.value
        (self.gear, self.programs) = (gear + old.filter { $0.project != nil }, programs)
        draw()
        if date != nil { reload() }
    }

    private func draw() {
        guard isReading || date != nil || conversations != nil || programs != nil || gear != nil || leftovers != nil else { return }
        let new = DevBlocks.tree(things, lens, coming: coming)
        if new != blocks { blocks = new }
    }
    /// What the first reading has not reached.
    private var coming: Set<DevBlocks.Family> {
        guard date == nil else { return [] }
        let waits: [DevBlocks.Family: Bool] = [.projects: leftovers == nil, .tools: programs == nil, .languages: users == nil, .talks: conversations == nil, .gear: gear == nil]
        return Set(waits.filter(\.value).keys)
    }
    var things: [DevBlocks.Thing] { DevBlocks.things(leftovers ?? [], programs ?? [], conversations ?? [], gear ?? [], sizes: sizes, owners: owners, newest: newest) }
    /// Where they are: a file in there is already in one of them.
    var places: Set<String> { Set((leftovers ?? []).map(\.path) + (conversations ?? []).map(\.file.path) + (programs ?? []).flatMap { $0.weighed.map(\.path) }) }

    /// False when there is nothing left to do.
    private func refresh() async -> Bool {
        let home = home, root = root
        if Date.now.timeIntervalSince(read) > 300 {
            read = .now
            let own = await Task.detached { Toolbox(home: home).own() }.value
            // The rest takes longer, and macOS may ask first: what is known already shows.
            if gear == nil { gear = own.gear; draw() }
            async let tools = Task.detached { Programs(home: home, root: root).all(own.gear) }.value
            let list = await Task.detached { Conversations(home: home).all() }.value
            (conversations, unreadable) = (list.found, list.unreadable)
            draw()
            let found = await tools
            let traces = await Task.detached(priority: .utility) { Conversations(home: home).traces() }.value
            await weigh(found, traces)
            // The languages come after the home folder.
            (programs, self.traces) = (found + (programs ?? []).filter { $0.language != nil }, traces)
            draw()
            let result = await Task.detached { (await Repos(home: home).all(list.found), Repos(home: home).folders(list.found)) }.value
            let all = await Task.detached { own + Toolbox(home: home).projects(result.1.found, besides: own) }.value
            (repos, refused) = (result.0.found, result.0.refused)
            (gear, unclear) = (all.gear, all.unreadable)
            isJudged = false
            // Something may have left meanwhile.
            forgetMissing()
            return true
        }
        guard !isJudged, let pieces, let repos else { return false }
        isJudged = true
        let traces = traces, judge = await judge(), gear = gear ?? []
        let users = Programs.Users(environments: pieces.filter { $0.kind == .build }.map(\.path), projects: repos.map { ($0.original ?? $0.name, $0.folder) })
        let languages = await Task.detached { Programs(home: home, root: root).languages(gear, for: users) }.value
        await weigh(languages, traces)
        (self.users, programs) = (users, (programs ?? []).filter { $0.language == nil } + languages)
        let found = await Task.detached {
            let found = await judge.all(repos, pieces, traces), own = Set(repos.map(\.id))
            // With all that is inside.
            return (found, Dictionary(uniqueKeysWithValues: found.filter { own.contains($0.id) }.map { one in (one.id, max(one.bytes, pieces.reduce(0) { $1.path == one.path || $1.path.hasPrefix(one.path + "/") ? $0 + $1.bytes : $0 })) }))
        }.value
        leftovers = found.0
        sizes.merge(found.1) { $1 }
        date = .now
        forgetMissing()
        return true
    }

    private func weigh(_ programs: [Program], _ traces: Traces) async {
        let weights = await Task.detached(priority: .utility) { await each(programs) { one in (id: one.id, bytes: one.weighed.reduce(0) { $0 + HomeScan.weight(of: $1) }, owner: Owner(one, traces)) } }.value
        for one in weights { (sizes[one.id], owners[one.id]) = (one.bytes, one.owner) }
    }

    /// Asks macOS at once: a program may have started since.
    private func judge() async -> Leftovers {
        let home = home, known = conversations
        return await Task.detached {
            let talks = known ?? Conversations(home: home).all().found
            return Leftovers(home: home, used: InUse.read(), titles: Dictionary(talks.map { ($0.key, $0.title) }) { first, _ in first }, rooms: Conversations(home: home).rooms(), running: Conversations(home: home).running(), talks: Talks(talks))
        }.value
    }
    func again(_ ones: [Leftover]) async -> [Leftover] {
        let judge = await judge()
        return await each(ones) { await judge.judged($0) }
    }
}
