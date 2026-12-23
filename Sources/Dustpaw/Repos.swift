import Foundation

/// One Git repo on this Mac.
struct Repo: Identifiable, Sendable {
    let folder: URL
    /// The repo this one is a second working copy of.
    var original: String?
    var branch: String?
    var commit: Date?
    var talks: [Tool: Int] = [:]

    var id: String { folder.path }
    var name: String { folder.lastPathComponent }
    /// Some people keep their settings in a repo that is the home folder itself.
    func holds(_ home: URL) -> Bool { (home.path + "/").hasPrefix(folder.path + "/") }
}

/// Finds the repos and asks Git about them. Nothing is changed, nothing is fetched, and no command hidden in a repo is run.
struct Repos: Sendable {
    /// What waits in a repo. `toPush` is nil without a remote branch.
    enum Pending: Equatable { case unknown, known(changes: Int, toPush: Int?) }

    /// What would be lost with a repo.
    enum Risk: Equatable { case unknown, changes, commits, loose, copies([String]) }

    var home = FileManager.default.homeDirectoryForCurrentUser

    /// Not /usr/bin/git: without the developer tools, calling it makes macOS offer to install them.
    static let git = ["/opt/homebrew/bin/git", "/usr/local/bin/git", "/Library/Developer/CommandLineTools/usr/bin/git", "/Applications/Xcode.app/Contents/Developer/usr/bin/git"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    /// Last commit first, with the folders that could not be read.
    func all(_ conversations: [Conversation]) async -> (found: [Repo], refused: [HomeScan.Refusal]) {
        var (folders, refused) = search()
        var talks: [String: [Tool: Int]] = [:], roots: [String: URL?] = [:]
        for conversation in conversations {
            guard let folder = conversation.folder else { continue }
            let root = roots[folder] ?? root(of: URL(fileURLWithPath: folder))
            roots[folder] = root
            guard let root else { continue }
            folders.append(root)
            talks[Self.real(root).path, default: [:]][conversation.tool, default: 0] += 1
        }
        var seen = Set<String>(), found: [Repo] = []
        // shortcut: one repo after the other, about 20 ms each; ask Git about several at once if someone has hundreds
        for folder in folders.map(Self.real) where seen.insert(folder.path).inserted {
            var repo = Repo(folder: folder, original: original(of: folder), talks: talks[folder.path] ?? [:])
            repo.branch = await git(["symbolic-ref", "--short", "-q", "HEAD"], in: folder)?.first
            repo.commit = await git(["rev-list", "-1", "--timestamp", "HEAD"], in: folder)?.first?.split(separator: " ").first.flatMap { Double($0) }.map(Date.init(timeIntervalSince1970:))
            found.append(repo)
        }
        return (found.sorted { ($0.commit ?? .distantPast) > ($1.commit ?? .distantPast) }, refused)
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

    /// `toPush` is about one branch: here, all of them and what is stashed.
    func risks(of repo: Repo) async -> [Risk] {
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
        let copies = copies(of: repo.folder)
        return copies.isEmpty ? risks : risks + [.copies(copies)]
    }

    /// Its other working copies. Each has a note here with its place: "/…/shop-app-login/.git".
    private func copies(of folder: URL) -> [String] {
        let notes = (try? FileManager.default.contentsOfDirectory(at: folder.appending(path: ".git/worktrees"), includingPropertiesForKeys: nil)) ?? []
        return notes.compactMap { note in
            guard let place = try? String(contentsOf: note.appending(path: "gitdir"), encoding: .utf8).trimmingCharacters(in: .newlines) else { return nil }
            let link = URL(fileURLWithPath: place, relativeTo: note)
            return FileManager.default.fileExists(atPath: link.path) ? link.standardizedFileURL.deletingLastPathComponent().lastPathComponent : nil
        }.sorted()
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

    private func root(of folder: URL) -> URL? {
        var folder = folder.standardizedFileURL
        while folder.path != "/" {
            if FileManager.default.fileExists(atPath: folder.appending(path: ".git").path) { return folder }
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
