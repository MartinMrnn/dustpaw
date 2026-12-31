import Foundation

/// What Mole finds but never deletes, and what the tools of a developer left behind. Dustpaw moves some of it to the Trash, once the user said yes to it.
struct YourCall: Sendable {
    /// Asked before the box is ticked.
    struct Question: Sendable, Identifiable {
        let card: String, files: [Report.File], text: String
        /// What the user was told could be lost, to look at again before the move.
        let told: [Report.Pick: [Repos.Risk]]
        /// One file out of several goes by its own name.
        let name: String
        var bytes: Double { files.reduce(0) { $0 + $1.bytes } }
        var id: [String] { [card] + files.map(\.name) }
    }

    static let worktrees = "AI agent worktrees", builds = "Build files", installer = "macOS installer"
    static let rooms = "Temporary folders", copies = "Finished copies", drafts = "Unsaved drafts"
    /// What needs no question: its card says why it can go.
    private static let proven: [String: (kind: Leftover.Kind, text: String)] = [
        rooms: (.temporary, "Drafts of conversations that are over."), copies: (.copy, "All their work is already in your projects."), builds: (.build, "Your tools download or make them again."),
    ]
    private static let xcode = Closing.App(name: "Xcode", key: "com.apple.dt.Xcode")
    /// They write in these folders all the time.
    static let apps: [String: [Closing.App]] = [
        "Docker data": [.init(name: "Docker", key: "com.docker.docker")], "OrbStack data": [.init(name: "OrbStack", key: "dev.kdrag0n.MacVirt")],
        "Xcode archives": [xcode], "Xcode builds": [xcode], "iPhone simulators": [.init(name: "Simulator", key: "com.apple.iphonesimulator"), xcode],
    ]

    var home = NSHomeDirectory(), tmp = "/private/tmp"
    var used: @Sendable () -> InUse? = { InUse.read() }
    var now: @Sendable () -> Date = { .now }
    var openApps = OpenApps()
    /// Returns where the item is now.
    var put: @Sendable (URL) throws -> URL = { try Trash.put($0) }

    // MARK: what may leave

    /// Only the folders known here, each under its own name: an update of Mole cannot add one.
    func canGo(_ card: String, _ path: String) -> Bool {
        guard isPlain(path) else { return false }
        // "claude-501/shop/4f2a…": the folder of one conversation, never one that holds several.
        if [Self.rooms, Self.drafts].contains(card) { return path.hasPrefix(tmp + "/") && path.dropFirst(tmp.count + 1).wholeMatch(of: /claude-\d+\/[^\/]+\/[^\/]+/) != nil }
        if card == Self.installer { return path.wholeMatch(of: /\/Applications\/Install macOS [^\/]+\.app/) != nil }
        guard path.hasPrefix(home + "/") else { return false }
        let inside = String(path.dropFirst(home.count + 1))
        return switch card {
        case "Docker data": inside == "Library/Containers/com.docker.docker/Data"
        // Not ~/OrbStack: that one shows the files of the running machines.
        case "OrbStack data": inside.wholeMatch(of: /Library\/Group Containers\/\w+\.dev\.orbstack\/data/) != nil
        case "Xcode archives": inside == "Library/Developer/Xcode/Archives"
        case "Xcode builds": inside == "Library/Developer/Xcode/DerivedData"
        case "iPhone simulators": inside == "Library/Developer/CoreSimulator/Devices"
        case "iPhone backups": inside == "Library/Application Support/MobileSync/Backup"
        case "LM Studio models": inside == ".lmstudio/models"
        case "pnpm packages": inside.wholeMatch(of: /(?:.+\/)?(?:pnpm\/store|\.pnpm-store)(?:\/v\d+)?/) != nil
        case Self.copies: Repos().original(of: URL(fileURLWithPath: path)) != nil
        case Self.worktrees: inside.contains(/(?:^|\/)worktrees\//) && Repos().original(of: URL(fileURLWithPath: path)) != nil
        case Self.builds: inside.contains("/") && !inside.hasPrefix("Library/") && !FileManager.default.fileExists(atPath: path + "/.git")
        default: false
        }
    }
    /// A folder reached without any link, that the user may move, and not a disk.
    private func isPlain(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        // macOS leaves out "/private" on its own.
        guard plain(url.standardizedFileURL.path) == plain(path), plain(url.resolvingSymlinksInPath().path) == plain(path),
              let kind = try? url.resourceValues(forKeys: [.isDirectoryKey, .isVolumeKey]), kind.isDirectory == true, kind.isVolume != true else { return false }
        return [url, url.deletingLastPathComponent()].allSatisfy { FileManager.default.isWritableFile(atPath: $0.path) }
    }

    /// Mole's lines as cards, with a checkbox for each file that may leave. `purge` is what `mo purge --dry-run` prints.
    func cards(_ steps: [Run.Step], purge: String = "") async -> [Report.Row] {
        let rows = Report.yours(steps), copies = rows.filter { $0.name == Self.worktrees }.flatMap { $0.files ?? [] }.flatMap(\.parts).flatMap(copies)
        return rows.map { row in
            var files: [Report.File] = switch row.name {
            case Self.worktrees: copies.map { file($0, weight: Double(HomeScan.weight(of: URL(fileURLWithPath: $0)))) }
            // Not those of a working copy: they leave with it.
            case Self.builds: purge.split(separator: "\n").compactMap(build).filter { one in !copies.contains { one.parts[0].hasPrefix($0 + "/") } }
            default: (row.files ?? []).map { one in
                var one = one
                if one.parts.count == 1, canGo(row.name, one.parts[0]) { one.canGo = true }
                return one
            }
            }
            if [Self.worktrees, Self.builds].contains(row.name) {
                files = files.filter { canGo(row.name, $0.parts[0]) }
                // Mole lists the projects of the last 7 days too, but does not offer them.
                guard !files.isEmpty else { return row.name == Self.builds && !purge.isEmpty ? Report.Row(name: row.name, text: "Used in the last 7 days.", bytes: row.bytes, files: row.files) : row }
            }
            return card(row.name, row.text, files)
        }.sorted { ($1.bytes, $0.name) < ($0.bytes, $1.name) }
    }
    private func card(_ name: String, _ text: String, _ files: [Report.File]) -> Report.Row {
        // Two with one name: each by its whole path.
        let twins = Dictionary(grouping: files, by: \.name).filter { $1.count > 1 }.keys
        let files = files.map { one in
            var one = one
            if twins.contains(one.name), let path = one.parts.first { one.name = short(path) }
            return one
        }.sorted { ($1.bytes, $0.name) < ($0.bytes, $1.name) }
        return Report.Row(name: name, text: text, bytes: files.reduce(0) { $0 + $1.bytes }, files: files)
    }

    /// What is proven has a part of its own, the rest stays the user's call. Nothing is in both.
    func sort(_ found: [Leftover], _ rows: [Report.Row]) async -> (leftovers: [Report.Row], yours: [Report.Row]) {
        let now = now(), known = Set(found.map(\.path)), offered = found.filter { $0.isOffered(now) }, gone = Set(offered.map(\.path))
        // Mole finds more kinds of build files, but does not ask who works on their project.
        let listed: [Report.File] = rows.first { $0.name == Self.builds }?.files ?? []
        let more = listed.filter { one in
            guard one.canGo == true, let path = one.parts.first, !known.contains(path) else { return false }
            return !gone.contains { path.hasPrefix($0 + "/") }
        }
        var builds: [Report.File] = []
        if !more.isEmpty { let judge = judge(); builds = await each(more) { await judge.fresh(.build, $0.parts[0]).isOffered(now) ? $0 : nil }.compactMap { $0 } }
        func files(_ name: String, _ ones: [Leftover]) -> [Report.File] { ones.filter { canGo(name, $0.path) }.map(file) }
        let leftovers: [Report.Row] = Self.proven.map { name, about in
            let own = files(name, offered.filter { $0.kind == about.kind })
            return card(name, about.text, name == Self.builds ? own + builds : own)
        }
        var yours: [Report.Row] = rows.compactMap { row in
            // "Used in the last 7 days." would sit next to the ones that can go.
            guard row.canGo else { return row.name == Self.builds && leftovers.contains { $0.name == row.name && $0.files?.isEmpty == false } ? nil : row }
            if row.name == Self.builds { return nil }
            return row.name == Self.worktrees ? card(row.name, row.text, (row.files ?? []).filter { !gone.contains($0.parts[0]) }) : row
        }
        yours.append(card(Self.drafts, "Temporary folders with work that exists nowhere else.", files(Self.drafts, found.filter { $0.isUnsaved(now) })))
        func all(_ rows: [Report.Row]) -> [Report.Row] { rows.filter { $0.files?.isEmpty != true }.sorted { ($1.bytes, $0.name) < ($0.bytes, $1.name) } }
        return (all(leftovers), all(yours))
    }
    private func file(_ one: Leftover) -> Report.File {
        let own = one.path.split(separator: "/").map(String.init)
        let name = switch one.kind { case .copy: "\(one.name) / \(own.last ?? "")"; case .build: own.suffix(2).joined(separator: " / "); case .temporary, .project: one.name }
        return .init(name: name, bytes: Double(one.goes), parts: [one.path], canGo: true, talks: one.talks.isEmpty ? nil : Dictionary(uniqueKeysWithValues: one.talks.map { ($0.rawValue, $1) }))
    }
    /// Asks macOS and Claude Code at once: a program may have started since.
    private func judge() -> Leftovers {
        let talks = Conversations(home: URL(fileURLWithPath: home))
        return Leftovers(home: URL(fileURLWithPath: home), used: used(), rooms: talks.rooms(), running: talks.running(), talks: Talks(talks.all().found), now: now())
    }

    /// The working copies of a container. The Codex app keeps them one level lower.
    private func copies(in container: String) -> [String] {
        func inside(_ folder: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).map { "\(folder)/\($0)" } }
        func isCopy(_ folder: String) -> Bool { Repos().original(of: URL(fileURLWithPath: folder)) != nil }
        return inside(container).flatMap { isCopy($0) ? [$0] : inside($0).filter(isCopy) }
    }
    /// "shop-app / fix-login": the project, then what sets this copy apart from it.
    private func file(_ copy: String, weight: Double) -> Report.File {
        let url = URL(fileURLWithPath: copy), project = Repos().original(of: url) ?? "", own = url.lastPathComponent
        return .init(name: "\(project) / \(own == project ? url.deletingLastPathComponent().lastPathComponent : own)", bytes: weight, parts: [copy], canGo: true)
    }
    /// "✓ [DRY RUN] ~/dev/notes/target, 2.1MB"
    private func build(_ line: Substring) -> Report.File? {
        guard let m = line.firstMatch(of: /\[DRY RUN\] ([~\/].*), ([\d.]+[KMGT]?B)\s*$/) else { return nil }
        let path = m.1.hasPrefix("~/") ? home + m.1.dropFirst() : String(m.1)
        return .init(name: path.split(separator: "/").suffix(2).joined(separator: " / "), bytes: Run.bytes(in: String(m.2)), parts: [path], canGo: true)
    }
    private func short(_ path: String) -> String { path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path }

    // MARK: the question

    /// The apps to close first, if one is open.
    @MainActor func closing(_ card: String) -> Closing? { Closing(Self.apps[card] ?? [], openApps) }

    func question(_ row: Report.Row, _ picks: [Report.Pick]) async -> Question {
        let files = (row.files ?? []).filter { file in picks.contains { $0.file == file.name } }
        var told: [Report.Pick: [Repos.Risk]] = [:]
        let hasRisks = [Self.worktrees, Self.drafts].contains(row.name), judge = row.name == Self.drafts ? judge() : nil
        if hasRisks { for file in files { told[Report.Pick(card: row.name, file: file.name)] = await risks(file, judge) } }
        var lines = hasRisks ? [Self.words(files.map { ($0.name, told[Report.Pick(card: row.name, file: $0.name)] ?? []) })] : [row.text]
        if row.name == Self.worktrees {
            let talks = Talks(Conversations(home: URL(fileURLWithPath: home)).all().found)
            lines += Removal.talks(Talks.count(files.flatMap { talks.inside($0.parts[0]) }), .copy, isOne: files.count == 1)
        }
        return Question(card: row.name, files: files, text: lines.joined(separator: "\n"), told: told, name: files.count == 1 ? files[0].name : row.name)
    }
    /// `judge` for a temporary folder, nil for a working copy.
    private func risks(_ file: Report.File, _ judge: Leftovers?) async -> [Repos.Risk] {
        if let one = await judge?.fresh(.temporary, file.parts[0]) { return one.isOver ? [.drafts(one.repos.count)] : [.inUse] }
        let folder = URL(fileURLWithPath: file.parts[0])
        return await Repos().risks(of: Repo(folder: folder, original: Repos().original(of: folder)))
    }
    /// Alone, a copy needs no name. Together, only those with something to lose are named.
    private static func words(_ copies: [(name: String, risks: [Repos.Risk])]) -> String {
        let risky = copies.filter { !$0.risks.isEmpty }
        if risky.isEmpty { return copies.count == 1 ? "All its changes are saved in the project." : "All their changes are saved in their projects." }
        if copies.count == 1 { return risky[0].risks.map(\.words).joined(separator: "\n") }
        return risky.prefix(4).map { "\($0.name): \($0.risks.map(\.words).joined(separator: " "))" }.joined(separator: "\n") + (risky.count > 4 ? "\nAnd \(risky.count - 4) more with changes." : "")
    }

    // MARK: the move

    /// Looks at each one again, then moves it. One that must stay does not hold back the others.
    func move(_ rows: [Report.Row], told: [Report.Pick: [Repos.Risk]]) async -> (moved: [Report.Row], refused: [Report.Row]) {
        var moved: [Report.Row] = [], refused: [Report.Row] = []
        let judge = rows.contains { Self.proven[$0.name] != nil || $0.name == Self.drafts } ? judge() : nil
        for row in rows {
            var gone: [Report.File] = [], stays: [Report.File] = [], reasons: [String] = []
            for file in row.files ?? [] {
                var reason = await refusal(row.name, file, told[Report.Pick(card: row.name, file: file.name)], judge), items = file.parts.prefix(1).map { URL(fileURLWithPath: $0) }
                if reason == nil, let kind = Self.proven[row.name]?.kind, let judge {
                    let one = await judge.fresh(kind, file.parts[0])
                    if one.isOffered(now()) { items = one.items } else { reason = "It changed since the scan. Scan again." }
                }
                if reason == nil { do { try bin(items) } catch { reason = error.localizedDescription } }
                if let reason { stays.append(file); if !reasons.contains(reason) { reasons.append(reason) } } else { gone.append(file) }
            }
            func card(_ files: [Report.File], _ text: String) -> Report.Row { .init(name: row.name, text: text, bytes: files.reduce(0) { $0 + $1.bytes }, files: files) }
            if !gone.isEmpty { moved.append(card(gone, "")) }
            if !stays.isEmpty { refused.append(card(stays, reasons.joined(separator: " "))) }
        }
        return (moved, refused)
    }
    /// All of it or nothing.
    private func bin(_ items: [URL]) throws {
        var moved: [(from: URL, to: URL)] = []
        do { for item in items { moved.append((item, try put(item))) } } catch {
            for one in moved.reversed() { try? FileManager.default.moveItem(at: one.to, to: one.from) }
            throw error
        }
    }
    private func refusal(_ card: String, _ file: Report.File, _ told: [Repos.Risk]?, _ judge: Leftovers?) async -> String? {
        if let app = Self.apps[card]?.first(where: { openApps.isOpen($0.key) }) { return "\(app.name) is open. Quit it, then scan again." }
        guard let path = file.parts.first, FileManager.default.fileExists(atPath: path) else { return "It’s no longer there." }
        guard canGo(card, path) else { return "It changed since the scan. Scan again." }
        if card == Self.worktrees, await risks(file, nil) != told { return "It changed since you checked it. Scan again." }
        if card == Self.drafts { let now = await risks(file, judge); if now == [.inUse] || now != told { return "It changed since you checked it. Scan again." } }
        return nil
    }
}
