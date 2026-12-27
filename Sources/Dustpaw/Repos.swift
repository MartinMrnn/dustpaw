import Foundation

/// One project on this Mac: a Git repo, or what an AI tool made in a hidden folder.
struct Repo: Identifiable, Sendable {
    let folder: URL
    /// The repo this one is a second working copy of.
    var original: String?
    var branch: String?
    var commit: Date?
    var talks: [Tool: Int] = [:]
    /// The AI tool that made it, in a hidden folder of its own.
    var maker: Tool?
    var hasGit = true
    /// Without Git: the last time one of its files changed.
    var changed: Date?
    /// The Claude app names these folders with numbers: the conversation says more.
    var title: String?
    /// The commits that carry the name of an AI tool, among the last 1,000.
    var signed: Signed?
    /// The last ones carry the address this Mac signs with.
    var isYours = false
    /// The files at its root that are written for AI tools.
    var guides: [String] = []

    struct Signed: Equatable, Sendable { let count: Int, all: Int, names: [String] }

    var id: String { folder.path }
    var name: String { title ?? folder.lastPathComponent }
    var last: Date? { commit ?? changed }
    var hasAI: Bool { maker != nil || !talks.isEmpty || signed != nil || !guides.isEmpty }
    /// The AI tools that left a trace in it.
    var tools: [Tool] {
        Tool.allCases.filter { tool in
            maker == tool || talks[tool] != nil || signed?.names.contains(tool.rawValue) == true || Repos.guides.contains { $0.tool == tool && guides.contains($0.file) }
        }
    }
    /// Some people keep their settings in a repo that is the home folder itself.
    func holds(_ home: URL) -> Bool { (home.path + "/").hasPrefix(folder.path + "/") }
}

/// Finds the projects and asks Git about them. Nothing is changed, nothing is fetched, and no command hidden in a repo is run.
struct Repos: Sendable {
    /// What waits in a repo. `toPush` is nil without a remote branch.
    enum Pending: Equatable { case unknown, known(changes: Int, toPush: Int?) }

    /// What would be lost with a repo.
    enum Risk: Equatable { case unknown, changes, commits, loose, copies([String]), history, inUse, drafts(Int) }

    /// What a project downloads again. `back` is nil when nothing there says how.
    struct Libraries: Equatable { let bytes: Int; let back: [String]? }

    var home = FileManager.default.homeDirectoryForCurrentUser

    /// Not /usr/bin/git: without the developer tools, calling it makes macOS offer to install them.
    static let git = ["/opt/homebrew/bin/git", "/usr/local/bin/git", "/Library/Developer/CommandLineTools/usr/bin/git", "/Applications/Xcode.app/Contents/Developer/usr/bin/git"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    /// How the AI tools sign: an address, since a person can be called Claude or Devin.
    private static let signatures = [
        ("noreply@anthropic.com", Tool.claude.rawValue), ("+claude[bot]@users.noreply.github.com", Tool.claude.rawValue), ("noreply@openai.com", Tool.codex.rawValue), ("cursoragent@cursor.com", Tool.cursor.rawValue),
        ("copilot@github.com", "GitHub Copilot"), ("+copilot@users.noreply.github.com", "GitHub Copilot"), ("devin-ai-integration[bot]", "Devin"), ("google-labs-jules[bot]", "Jules"), ("aider@aider.chat", "Aider"),
    ]
    /// Written for AI tools, with the tool when only one of the four reads it.
    static let guides: [(file: String, tool: Tool?)] = [
        ("CLAUDE.md", .claude), ("CLAUDE.local.md", .claude), (".claude", .claude), ("AGENTS.md", nil), (".agents", nil), ("GEMINI.md", .antigravity),
        (".codex", .codex), (".cursor", .cursor), (".cursorrules", .cursor), (".github/copilot-instructions.md", nil),
    ]

    /// Last change first, with the folders that could not be read.
    func all(_ conversations: [Conversation]) async -> (found: [Repo], refused: [HomeScan.Refusal]) {
        var (folders, refused) = search()
        let made = made()
        folders += made.map(\.folder)
        let makers = Dictionary(made.map { ($0.folder.path, $0.maker) }) { first, _ in first }
        var talks: [String: [Tool: Int]] = [:], titles: [String: String] = [:], roots: [String: URL?] = [:]
        for conversation in conversations {
            guard let folder = conversation.folder else { continue }
            let root = roots[folder] ?? root(of: URL(fileURLWithPath: folder), or: makers)
            roots[folder] = root
            guard let root else { continue }
            folders.append(root)
            talks[Self.real(root).path, default: [:]][conversation.tool, default: 0] += 1
            // The last one used comes first.
            if titles[Self.real(root).path] == nil { titles[Self.real(root).path] = conversation.title }
        }
        // Most are in a folder of the project where nobody looks.
        folders += folders.flatMap(copies)
        var seen = Set<String>(), found: [Repo] = []
        // shortcut: one repo after the other, about 20 ms each; ask Git about several at once if someone has hundreds
        for folder in folders.map(Self.real) where seen.insert(folder.path).inserted {
            var repo = Repo(folder: folder, original: original(of: folder), talks: talks[folder.path] ?? [:])
            if repo.original == nil, !isCloned(folder) { repo.maker = makers[folder.path] }
            // In the home folder, they are the settings of the tools.
            if folder != Self.real(home) { repo.guides = Self.guides.map(\.file).filter { folder.appending(path: $0).isThere } }
            guard Self.hasGit(folder) else {
                (repo.hasGit, repo.changed) = (false, lastChange(in: folder))
                if repo.maker == .claude { repo.title = titles[folder.path] }
                found.append(repo)
                continue
            }
            repo.branch = await git(["symbolic-ref", "--short", "-q", "HEAD"], in: folder)?.first
            (repo.commit, repo.signed, repo.isYours) = await history(of: folder)
            found.append(repo)
        }
        return (found.sorted { ($0.last ?? .distantPast) > ($1.last ?? .distantPast) }, refused)
    }

    /// When the last commit was made, and which of the last ones an AI tool signed.
    private func history(of folder: URL) async -> (last: Date?, signed: Repo.Signed?, isYours: Bool) {
        // Not `git log`: the settings of a repo can make it run a program.
        let lines = await git(["rev-list", "-n", "1000", "--format=>%ct %ae %(trailers:key=Co-authored-by,valueonly,unfold,separator=%x20)", "HEAD"], in: folder) ?? []
        let commits = lines.filter { $0.hasPrefix(">") }.map { $0.dropFirst().lowercased() }
        let names = commits.map { commit in Self.signatures.filter { commit.contains($0.0) }.map(\.1) }, count = names.filter { !$0.isEmpty }.count
        let you = commits.isEmpty ? nil : await git(["config", "--get", "user.email"], in: folder)?.first?.lowercased()
        return (commits.first?.split(separator: " ").first.flatMap { Double($0) }.map(Date.init(timeIntervalSince1970:)),
                count == 0 ? nil : .init(count: count, all: commits.count, names: Set(names.joined()).sorted()),
                you.map { you in !you.isEmpty && commits.contains { $0.contains(" \(you) ") } } ?? false)
    }

    /// The projects, without their second working copies.
    func folders(_ conversations: [Conversation]) -> (found: [URL], refused: [HomeScan.Refusal]) {
        let (folders, refused) = search()
        let worked = Set(conversations.compactMap(\.folder)).compactMap { root(of: URL(fileURLWithPath: $0)) }
        var seen = Set<String>()
        return ((folders + worked).map(Self.real).filter { seen.insert($0.path).inserted && original(of: $0) == nil }, refused)
    }

    /// Nil without Git.
    func pending(_ repo: Repo) async -> Pending? {
        guard Self.git != nil else { return nil }
        // `git status` runs the filters a repo's own settings define, and a downloaded repo can hide any command there.
        let filters = await git(["config", "--show-scope", "--get-regexp", "^filter\\."], in: repo.folder) ?? []
        guard !filters.contains(where: { $0.hasPrefix("local") || $0.hasPrefix("worktree") }),
              let status = await git(["status", "--porcelain=v2", "--branch", "--ignore-submodules=all"], in: repo.folder) else { return .unknown }
        // "# branch.ab +2 -0": commits the remote branch lacks, then the ones it has more.
        let ahead = status.first { $0.hasPrefix("# branch.ab ") }?.split(separator: " ")[2].dropFirst()
        return .known(changes: status.filter { !$0.hasPrefix("#") }.count, toPush: ahead.flatMap { Int($0) })
    }

    /// Its `node_modules` and its Python environments. Nil when it has none.
    func libraries(of repo: Repo) -> Libraries? {
        let policy = HomeScan.stopDownloads()
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, policy) }
        var node: [URL] = [], python: [URL] = []
        func look(in folder: URL, levels: Int) {
            let inside = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
            for child in inside where (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                if child.lastPathComponent == "node_modules" { node.append(child) } else if child.appending(path: "pyvenv.cfg").isThere { python.append(child) } else if levels > 0, !child.lastPathComponent.hasPrefix(".") { look(in: child, levels: levels - 1) }
            }
        }
        look(in: repo.folder, levels: 3)
        guard !node.isEmpty || !python.isEmpty else { return nil }
        func way(_ ways: [(file: String, command: String)]) -> String? { ways.first { repo.folder.appending(path: $0.file).isThere }?.command }
        let ways = [node.isEmpty ? [] : [way([("package-lock.json", "npm install"), ("pnpm-lock.yaml", "pnpm install"), ("yarn.lock", "yarn install"), ("bun.lock", "bun install")])], python.isEmpty ? [] : [way([("uv.lock", "uv sync")])]].flatMap { $0 }
        return Libraries(bytes: (node + python).reduce(0) { $0 + HomeScan.weight(of: $1) }, back: ways.contains(nil) ? nil : ways.compactMap { $0 })
    }

    /// `toPush` is about one branch: here, all of them and what is stashed.
    func risks(of repo: Repo) async -> [Risk] {
        guard repo.hasGit else { return repo.maker == .claude && !repo.talks.isEmpty ? [.history, .inUse] : [.history] }
        guard case .known(let changes, _) = await pending(repo) else { return [.unknown] }
        var risks: [Risk] = changes > 0 ? [.changes] : []
        // The commits of a second working copy are in the first one.
        if repo.original == nil {
            guard let count = await git(["rev-list", "--count", "--all", "--not", "--remotes"], in: repo.folder)?.first else { return [.unknown] }
            if count != "0" { risks.append(.commits) }
        } else {
            // Except those made without a branch: Git forgets them some time after the copy is gone.
            guard let count = await git(["rev-list", "--count", "HEAD", "--not", "--branches", "--remotes", "--tags"], in: repo.folder)?.first else { return [.unknown] }
            if count != "0" { risks.append(.loose) }
        }
        let copies = copies(of: repo.folder).map(\.lastPathComponent).sorted()
        return copies.isEmpty ? risks : risks + [.copies(copies)]
    }

    /// Whether all the work in there is in the main branch. Nil when Git can’t tell.
    struct Merged: Equatable, Sendable { let isDone: Bool?; var site: String? }

    /// Of a second working copy, only what it has out. Of a project, every branch and what is stashed.
    func merged(_ repo: Repo) async -> Merged {
        let folder = repo.folder, isCopy = repo.original != nil
        // The projects inside a project have a life of their own.
        guard repo.hasGit, !folder.appending(path: ".gitmodules").isThere, case .known(let changes, _) = await pending(repo),
              let refs = await git(["for-each-ref", "--format=%(refname) %(symref)"], in: folder)?.map({ $0.split(separator: " ").map(String.init) }) else { return Merged(isDone: nil) }
        let names = refs.compactMap(\.first), hasRemote = names.contains { $0.hasPrefix("refs/remotes/") }
        guard changes == 0, isCopy || !names.contains("refs/stash") && copies(of: folder).isEmpty else { return Merged(isDone: false) }
        // Without a site, the project next to a copy is the one that keeps the work.
        let main = refs.first { $0.count > 1 && $0[0] == "refs/remotes/origin/HEAD" }?[1] ?? ["main", "master"].map { (hasRemote ? "refs/remotes/origin/" : "refs/heads/") + $0 }.first(where: names.contains)
        guard let main, isCopy || hasRemote else { return Merged(isDone: false) }
        for tip in ["HEAD"] + (isCopy ? [] : names.filter { $0.hasPrefix("refs/heads/") }) { guard await isIn(main, tip, folder) else { return Merged(isDone: false) } }
        let address = hasRemote ? await git(["config", "--get", "remote.origin.url"], in: folder)?.first ?? "" : ""
        return Merged(isDone: true, site: [("github.com", "GitHub"), ("gitlab.com", "GitLab"), ("bitbucket.org", "Bitbucket")].first { address.contains($0.0) }?.1)
    }
    /// Each file, as it is in there, is or was in the main branch: a merge often makes one commit out of many.
    /// shortcut: a file changed again while it was merged says no; it only makes someone keep a copy
    private func isIn(_ main: String, _ tip: String, _ folder: URL) async -> Bool {
        guard let base = await git(["merge-base", main, tip], in: folder)?.first else { return false }
        /// ":100644 100644 <before> <after> M\tnotes.txt": what a file became.
        func files(_ arguments: [String]) async -> Set<String>? {
            await git(arguments, in: folder).map { Set($0.filter { $0.hasPrefix(":") }.map { line in line.split(separator: " ", maxSplits: 3).last.map(String.init) ?? "" }) }
        }
        let how = ["--raw", "--no-renames", "--no-abbrev", "--no-ext-diff", "--no-textconv"]
        guard let own = await files(["diff-tree", "-r"] + how + [base, tip]) else { return false }
        if own.isEmpty { return true }
        // The settings of a repo can make `log` check signatures, with any program.
        guard let there = await files(["log", "--no-show-signature", "--first-parent", "-m", "--format="] + how + ["\(base)..\(main)"]) else { return false }
        return own.isSubset(of: there)
    }

    /// What Git leaves out and no tool makes again, such as `.env`: names only, nothing is opened. Nil when Git can’t tell.
    func onlyHere(_ folder: URL) async -> [String]? {
        let lines = await git(["-c", "core.quotePath=false", "ls-files", "--others", "--ignored", "--exclude-standard", "--directory"], in: folder)
        // A name with quotes would not lead to its file.
        guard let lines, !lines.contains(where: { $0.hasPrefix("\"") }) else { return nil }
        return lines.map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 }.filter { name in
            ![".DS_Store", "__pycache__"].contains((name as NSString).lastPathComponent) && !Cutter.isBuild(folder.path + "/" + name)
        }
    }

    /// Its other working copies. Each has a note here with its place: "/…/shop-app-login/.git".
    private func copies(of folder: URL) -> [URL] {
        let notes = (try? FileManager.default.contentsOfDirectory(at: folder.appending(path: ".git/worktrees"), includingPropertiesForKeys: nil)) ?? []
        return notes.compactMap { note in
            guard let place = try? String(contentsOf: note.appending(path: "gitdir"), encoding: .utf8).trimmingCharacters(in: .newlines) else { return nil }
            let link = URL(fileURLWithPath: place, relativeTo: note)
            return FileManager.default.fileExists(atPath: link.path) ? link.standardizedFileURL.deletingLastPathComponent() : nil
        }
    }

    private func git(_ arguments: [String], in folder: URL) async -> [String]? {
        guard let git = Self.git else { return nil }
        let safe = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-C", folder.path]
        // Some repos fetch what they miss on the way: not here.
        return try? await Mole.lines(safe + arguments, executable: git, adding: ["GIT_NO_LAZY_FETCH": "1", "GIT_TERMINAL_PROMPT": "0"]).reduce(into: []) { $0.append($1) }
    }

    private func search() -> (found: [URL], refused: [HomeScan.Refusal]) {
        let policy = HomeScan.stopDownloads()
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, policy) }
        var found: [URL] = [], refused: [HomeScan.Refusal] = []
        walk(home, levels: 6, &found, &refused)
        return (found, refused)
    }
    private func walk(_ folder: URL, levels: Int, _ found: inout [URL], _ refused: inout [HomeScan.Refusal]) {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey]
        let inside: [URL]
        do { inside = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) } catch {
            // macOS says EPERM, the permissions of the folder say EACCES. A folder that stayed in iCloud says something else.
            let code = ((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError)?.code ?? 0
            if [EPERM, EACCES].contains(Int32(code)) { refused.append(.init(path: folder.path, isProtected: code == EPERM)) }
            return
        }
        if inside.contains(where: { $0.lastPathComponent == ".git" }) {
            found.append(folder)
            // Some people keep their settings in a repo that is the home folder itself.
            if levels < 6 { return }
        }
        guard levels > 0 else { return }
        for child in inside where !child.lastPathComponent.hasPrefix(".") && !["Library", "node_modules", "Pods", "DerivedData"].contains(child.lastPathComponent) {
            // Packages look like files: apps, and the photo library that macOS guards.
            guard let kind = try? child.resourceValues(forKeys: keys), kind.isDirectory == true, kind.isPackage != true else { continue }
            walk(child, levels: levels - 1, &found, &refused)
        }
    }

    /// What two of the tools made in hidden folders of their own: the repos in there, or else the folder itself.
    private func made() -> [(folder: URL, maker: Tool)] {
        func inside(_ folder: URL) -> [URL] {
            let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
            return all.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
        }
        let places = inside(home.appending(path: ".gemini/antigravity/scratch")).map { ($0, Tool.antigravity) }
            + inside(home.appending(path: "Library/Application Support/Claude/scratch-workspaces")).flatMap(inside).flatMap(inside).map { ($0, Tool.claude) }
        return places.flatMap { folder, maker -> [(folder: URL, maker: Tool)] in
            let repos = Self.hasGit(folder) ? [folder] : inside(folder).filter(Self.hasGit)
            let isEmpty = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles))?.isEmpty ?? true
            return (repos.isEmpty && !isEmpty ? [folder] : repos).map { (Self.real($0), maker) }
        }
    }

    /// Without the parts that a tool downloads again.
    private func lastChange(in folder: URL) -> Date? {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys))
        var last: Date?
        while let file = files?.nextObject() as? URL {
            if file.lastPathComponent == "node_modules" { files?.skipDescendants(); continue }
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true, let date = values.contentModificationDate else { continue }
            last = max(last ?? date, date)
        }
        return last
    }

    static func hasGit(_ folder: URL) -> Bool { FileManager.default.fileExists(atPath: folder.appending(path: ".git").path) }
    /// It came from somewhere else, or it is kept there too.
    private func isCloned(_ folder: URL) -> Bool { (try? String(contentsOf: folder.appending(path: ".git/config"), encoding: .utf8))?.contains("[remote ") == true }

    private func root(of folder: URL, or made: [String: Tool] = [:]) -> URL? {
        var folder = folder.standardizedFileURL
        while folder.path != "/" {
            if Self.hasGit(folder) || made[Self.real(folder).path] != nil { return folder }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    /// In a second working copy, .git is a file: "gitdir: /…/shop-app/.git/worktrees/fix-login".
    func original(of folder: URL) -> String? {
        guard let link = try? String(contentsOf: folder.appending(path: ".git"), encoding: .utf8), let end = link.range(of: "/.git/worktrees/") else { return nil }
        return link[..<end.lowerBound].split(separator: "/").last.map(String.init)
    }

    private static func real(_ folder: URL) -> URL { folder.resolvingSymlinksInPath() }
}
