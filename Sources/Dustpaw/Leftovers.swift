import Foundation

/// A project, a copy of one, its build files, or a temporary folder: with who made it, and whether it can go.
struct Leftover: Identifiable, Equatable, Sendable {
    /// `copy`: a second working copy an AI tool made.
    enum Kind: Sendable { case copy, project, build, temporary }
    let kind: Kind
    let path: String
    /// Of the project it belongs to, or of its conversation.
    let name: String
    /// Where someone works on it. For build files, their project.
    let root: String
    var owner = Owner.unknown
    /// With its build files, when they leave with it.
    var bytes = 0
    var added = Date.distantPast, changed = Date.distantPast
    /// Temporary folders only: the repos inside.
    var repos: [String] = []

    var state = Block.State.unknown
    /// What exists only here, from its folder: it stays.
    var stays: [String] = []
    var kept = 0
    /// Where all its work is: "GitHub".
    var site: String?

    var id: String { path }
    var goes: Int { max(0, bytes - kept) }

    /// What to move so that nothing in `stays` is even touched.
    var items: [URL] { Self.items(in: URL(fileURLWithPath: path), but: stays.map { "\(path)/\($0)" }) }
    private static func items(in folder: URL, but kept: [String]) -> [URL] {
        guard !kept.isEmpty else { return [folder] }
        let inside = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted().map { folder.appending(path: $0) }
        return inside.filter { !kept.contains($0.path) }.flatMap { child in items(in: child, but: kept.filter { $0.hasPrefix(child.path + "/") }) }
    }
}

/// Says what can go. Blue asks for every proof; one that is missing leaves a doubt, and a doubt never goes.
struct Leftovers: Sendable {
    var home = FileManager.default.homeDirectoryForCurrentUser
    /// Nil when macOS does not say where programs work.
    let used: InUse?
    /// The conversations of Claude Code by their identifier.
    var titles: [String: String] = [:]
    /// The ones that go on. Nil when Claude Code does not say.
    var running: Set<String>? = []
    var now = Date.now

    func all(_ repos: [Repo], _ pieces: [Piece], _ traces: Traces) async -> [Leftover] {
        // A repo in a temporary folder leaves with it.
        let passing = pieces.filter { $0.kind == .temporary && Owner.tool(of: $0.path) != nil }, repos = repos.filter { repo in !passing.contains { plain(repo.folder.path).hasPrefix(plain($0.path) + "/") } }
        let known = Dictionary(pieces.map { ($0.path, $0) }) { first, _ in first }, roots = Dictionary(repos.map { ($0.folder.path, $0) }) { first, _ in first }
        func root(of path: String) -> Repo? {
            var folder = (path as NSString).deletingLastPathComponent
            while folder.count > 1 { if let repo = roots[folder] { return repo }; folder = (folder as NSString).deletingLastPathComponent }
            return nil
        }
        var builds: [String: [Leftover]] = [:]
        for piece in pieces where piece.kind == .build {
            let project = root(of: piece.path), parent = (piece.path as NSString).deletingLastPathComponent
            // Out of any project and out of sight, it belongs to an app.
            guard project != nil || parent.hasPrefix(home.path + "/") && !parent.dropFirst(home.path.count).contains("/.") else { continue }
            let folder = project?.folder.path ?? parent
            builds[folder, default: []].append(Leftover(kind: .build, path: piece.path, name: project?.name ?? (parent as NSString).lastPathComponent, root: folder, owner: project.map { Owner($0, traces) } ?? .unknown, bytes: piece.bytes, added: piece.added, changed: piece.changed))
        }
        let projects = repos.filter { !$0.holds(home.resolvingSymlinksInPath()) }.map { repo -> Leftover in
            let path = repo.folder.path, piece = known[path], owner = Owner(repo, traces), own = builds[path] ?? []
            var isMade = false
            if case .tool = owner { isMade = repo.original != nil }
            return Leftover(kind: isMade ? .copy : .project, path: path, name: isMade ? repo.original! : repo.name, root: path, owner: owner,
                            bytes: piece?.bytes ?? HomeScan.weight(of: repo.folder) - own.reduce(0) { $0 + $1.bytes }, added: piece?.added ?? repo.last ?? .distantPast,
                            changed: ([piece?.changed, repo.last] + own.map(\.changed)).compactMap { $0 }.max() ?? .distantPast)
        }
        let temporary = passing.map { piece -> Leftover in
            let inside = pieces.filter { $0.path.hasPrefix(piece.path + "/") }, key = (piece.path as NSString).lastPathComponent
            return Leftover(kind: .temporary, path: piece.path, name: titles[key] ?? (UUID(uuidString: key) == nil ? key : "Deleted conversation"), root: piece.path, owner: Owner.tool(of: piece.path).map(Owner.tool) ?? .unknown,
                            bytes: inside.reduce(piece.bytes) { $0 + $1.bytes }, added: piece.added, changed: inside.reduce(piece.changed) { max($0, $1.changed) }, repos: inside.filter(\.hasGit).map(\.path))
        }
        // Each one waits for Git most of the time.
        var judged = await each(projects + temporary) { await self.judged($0) }
        for index in judged.indices where judged[index].kind != .temporary && judged[index].state == .unused {
            judged[index].bytes += (builds.removeValue(forKey: judged[index].path) ?? []).reduce(0) { $0 + $1.bytes }
        }
        return judged + (await each(builds.values.flatMap { $0 }) { await self.judged($0) })
    }

    /// Asked again right before it goes.
    func judged(_ one: Leftover) async -> Leftover {
        var one = one
        (one.state, one.stays, one.site) = await verdict(one)
        one.kept = one.stays.reduce(0) { $0 + HomeScan.weight(of: URL(fileURLWithPath: "\(one.path)/\($1)")) }
        return one
    }

    private typealias Verdict = (state: Block.State, stays: [String], site: String?)
    private func verdict(_ one: Leftover) async -> Verdict {
        guard let used else { return (.unknown, [], nil) }
        if used.holds(one.root) { return (.inUse, [], nil) }
        switch one.kind {
        case .build: return (.unused, [], nil)
        case .temporary:
            let key = (one.path as NSString).lastPathComponent
            // Claude Code names it after its conversation, even once that one is deleted. Any other name says nothing.
            guard let running, UUID(uuidString: key) != nil else { return (.unknown, [], nil) }
            if running.contains(key) { return (.inUse, [], nil) }
            var stays: [String] = []
            for repo in one.repos {
                let inside = await settled(URL(fileURLWithPath: repo))
                guard inside.state == .unused else { return inside }
                stays += inside.stays.map { "\(repo)/\($0)".dropFirst(one.path.count + 1) }.map(String.init)
            }
            return (.unused, stays, nil)
        case .copy, .project:
            // A copy that was just made has nothing in it yet.
            let limit = Calendar.current.date(byAdding: one.kind == .copy ? .day : .month, value: one.kind == .copy ? -1 : -6, to: now)!
            return one.changed > limit ? (.inUse, [], nil) : await settled(URL(fileURLWithPath: one.path))
        }
    }
    /// All its work is somewhere else.
    private func settled(_ folder: URL) async -> Verdict {
        let repos = Repos(home: home), work = await repos.merged(Repo(folder: folder, original: repos.original(of: folder), hasGit: Repos.hasGit(folder)))
        guard let isDone = work.isDone else { return (.unknown, [], nil) }
        guard isDone else { return (.inUse, [], nil) }
        return await repos.onlyHere(folder).map { (.unused, $0, work.site) } ?? (.unknown, [], nil)
    }
}

/// Six at once, and the answers in the same order.
func each<T: Sendable, R: Sendable>(_ items: [T], _ work: @escaping @Sendable (T) async -> R) async -> [R] {
    await withTaskGroup(of: (Int, R).self) { group in
        var answers = [R?](repeating: nil, count: items.count), next = min(6, items.count)
        for index in 0..<next { let item = items[index]; group.addTask { (index, await work(item)) } }
        while let (index, answer) = await group.next() {
            answers[index] = answer
            if next < items.count { let place = next, item = items[place]; next += 1; group.addTask { (place, await work(item)) } }
        }
        return answers.compactMap { $0 }
    }
}
