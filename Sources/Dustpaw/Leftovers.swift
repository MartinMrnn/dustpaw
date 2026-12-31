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
    /// Build files only: the last change in their project.
    var worked = Date.distantPast
    /// Temporary folders only: the repos inside.
    var repos: [String] = []

    var state = Block.State.unknown
    /// Temporary folders only: its conversation is over, whatever is inside.
    var isOver = false
    /// What exists only here, from its folder: it stays.
    var stays: [String] = []
    var kept = 0
    /// Where all its work is: "GitHub".
    var site: String?
    /// The conversations that took place in it.
    var talks: [Tool: Int] = [:]

    var id: String { path }
    var goes: Int { max(0, bytes - kept) }

    /// Proven, and left alone for long enough for a scan to offer it. A project is not a leftover.
    func isOffered(_ now: Date = .now) -> Bool {
        guard state == .unused else { return false }
        return switch kind {
        case .temporary: changed < now - 86_400
        // The same week as Mole.
        case .build: worked < now - 7 * 86_400
        case .copy: true
        case .project: false
        }
    }
    /// The conversation is over, and left work that exists nowhere else.
    func isUnsaved(_ now: Date = .now) -> Bool { isOver && state != .unused && !repos.isEmpty && changed < now - 86_400 }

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
    /// The ones that name a temporary folder as theirs, by its path. A copied conversation names the folder of the first one.
    var rooms: [String: Set<String>] = [:]
    /// The ones that go on. Nil when Claude Code does not say.
    var running: Set<String>? = []
    var talks = Talks([])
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
            let inside = pieces.filter { $0.path.hasPrefix(piece.path + "/") }, talks = talks(in: piece.path)
            return Leftover(kind: .temporary, path: piece.path, name: talks.compactMap { titles[$0] }.min() ?? (talks.isEmpty ? (piece.path as NSString).lastPathComponent : "Deleted conversation"), root: piece.path, owner: Owner.tool(of: piece.path).map(Owner.tool) ?? .unknown,
                            bytes: inside.reduce(piece.bytes) { $0 + $1.bytes }, added: piece.added, changed: inside.reduce(piece.changed) { max($0, $1.changed) }, repos: ([piece] + inside).filter(\.hasGit).map(\.path))
        }
        for one in projects { for index in builds[one.path]?.indices ?? 0..<0 { builds[one.path]![index].worked = one.changed } }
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
        // In build files, a conversation only passed by: its folder is the project.
        if one.kind != .build { one.talks = Talks.count(talks.inside(one.path)) }
        (one.state, one.stays, one.site) = await verdict(one)
        one.kept = one.stays.reduce(0) { $0 + HomeScan.weight(of: URL(fileURLWithPath: "\(one.path)/\($1)")) }
        one.isOver = one.kind == .temporary && used?.holds(one.root) == false && isOver(one.path) == true
        return one
    }
    /// The same from its path alone: a report may be older than this launch, and a lot can change under a folder.
    func fresh(_ kind: Leftover.Kind, _ path: String) async -> Leftover {
        var root = path
        if kind == .build {
            root = (path as NSString).deletingLastPathComponent
            var folder = root
            while folder.hasPrefix(home.path + "/") { if access(folder + "/.git", F_OK) == 0 { root = folder; break }; folder = (folder as NSString).deletingLastPathComponent }
        }
        let folder = URL(fileURLWithPath: root), inside = Place(folder: folder, kind: .temporary).read()
        // The files right in it are nobody's piece.
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []).compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        let changed = (inside.map(\.changed) + files).max() ?? .distantPast
        return await judged(Leftover(kind: kind, path: path, name: (path as NSString).lastPathComponent, root: root, changed: changed, worked: changed,
                                     repos: kind == .temporary ? (access(root + "/.git", F_OK) == 0 ? [root] : []) + inside.filter(\.hasGit).map(\.path) : []))
    }

    /// Claude Code names a folder after its conversation, even once that one is deleted, or by a number. Empty when nothing says whose it is.
    private func talks(in folder: String) -> Set<String> {
        let name = (folder as NSString).lastPathComponent
        return UUID(uuidString: name) == nil ? rooms[plain(folder)] ?? [] : [name]
    }
    /// Nil when nobody can tell.
    private func isOver(_ folder: String) -> Bool? {
        let talks = talks(in: folder)
        return talks.isEmpty ? nil : running.map { $0.isDisjoint(with: talks) }
    }

    private typealias Verdict = (state: Block.State, stays: [String], site: String?)
    private func verdict(_ one: Leftover) async -> Verdict {
        guard let used else { return (.unknown, [], nil) }
        if used.holds(one.root) { return (.inUse, [], nil) }
        switch one.kind {
        case .build: return (.unused, [], nil)
        case .temporary:
            guard let isOver = isOver(one.path) else { return (.unknown, [], nil) }
            if !isOver { return (.inUse, [], nil) }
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
            // Someone may go back to a recent conversation, and it needs this folder. One without a date may be recent.
            let isRecent = talks.inside(one.path).contains { ($0.used ?? now) > now - 30 * 86_400 }
            return one.changed > limit || isRecent ? (.inUse, [], nil) : await settled(URL(fileURLWithPath: one.path))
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
