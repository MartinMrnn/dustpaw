import Accessibility
import Foundation
import Observation

/// The newest version of something, the day someone asked. Nil when its site doesn't say.
struct Newest: Codable, Equatable, Sendable {
    var version: String?
    let date: Date

    static func isNewer(_ version: String, than own: String) -> Bool {
        func plain(_ text: some StringProtocol) -> String { String(text.trimmingPrefix("v")).replacing(/(\.0)+$/, with: "") }
        // "2.0" comes after "2.0-rc1".
        let isEven = version.contains("-") == own.contains("-"), order = plain(isEven ? version : String(version.prefix { $0 != "-" })).compare(plain(isEven ? own : String(own.prefix { $0 != "-" })), options: .numeric)
        return order == .orderedDescending || order == .orderedSame && !isEven && own.contains("-")
    }
    /// From 1 to 2, something may work differently. From 2026 to 2027, it is only the year.
    static func isBig(_ version: String, from own: String) -> Bool {
        func first(_ text: String) -> Int? { Int(text.trimmingPrefix("v").prefix { $0.isNumber }) }
        guard let new = first(version), let old = first(own) else { return false }
        return new != old && new < 1000
    }
}

protocol Updatable {
    /// The same after an update, even when its folder has another name.
    var key: String { get }
    /// Nil for what is made of several, such as the libraries of a Python: the answer is then the names of the late ones.
    var version: String? { get }
}
extension Updatable {
    /// Only when there is one.
    func newer(_ newest: [String: Newest]) -> String? {
        guard let latest = newest[key]?.version, !latest.isEmpty else { return nil }
        return version.map { Newest.isNewer(latest, than: $0) } ?? true ? latest : nil
    }
}
extension Program: Updatable {
    var key: String { upgrade ?? id }
    /// Its installer can, and says which version is the last. What does not come from a public shop keeps its name for itself.
    var canUpdate: Bool { upgrade != nil && !isPrivate && installer != .bun && (version != nil || installer == .pip) }
}
extension Gear: Updatable {
    var key: String { upgrade ?? id }
    /// The others are files, or online.
    var canUpdate: Bool { kind == .plugin && upgrade != nil }
}
extension AppItem: Updatable { var key: String { path } }

/// Asks for the newest versions. It goes online, so only after a click. Only names leave, for the site each one comes from, and the country for the App Store: it has one shop for each.
struct Updates: Sendable {
    /// `silent`: no answer, which says nothing of the tool.
    enum Answer: Equatable, Sendable { case version(String), cantTell, silent }
    /// What an address holds, nil when there is nothing there for us. A parameter, so that no test goes online.
    typealias Ask = @Sendable (URL) async throws -> Data?

    let starter: Starter
    var ask: Ask = Updates.online

    /// By default, a request also gives the version of macOS and the languages of its user.
    static var settings: URLSessionConfiguration {
        let settings = URLSessionConfiguration.ephemeral
        (settings.timeoutIntervalForRequest, settings.httpShouldSetCookies, settings.httpAdditionalHeaders) = (15, false, ["User-Agent": "Dustpaw", "Accept-Language": "en"])
        return settings
    }
    static let online: Ask = { url in
        let (data, answer) = try await URLSession(configuration: settings).data(from: url)
        switch (answer as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 401, 403, 404, 410: return nil
        default: throw URLError(.badServerResponse)
        }
    }

    func all(_ programs: [Program], _ gear: [Gear], _ apps: [AppItem]) async -> [String: Answer] {
        async let brewed = homebrew(programs.filter { $0.installer == .homebrew })
        async let tools = each(programs.filter { $0.installer != .homebrew }) { (key: $0.key, answer: await version(of: $0)) }
        async let plugged = plugins(gear.filter(\.canUpdate))
        async let made = each(gear.filter { $0.kind == .skill && $0.origin == nil && $0.project == nil }) { (key: $0.key, answer: await skill($0)) }
        async let owned = each(apps.filter { $0.version != nil }) { (key: $0.key, answer: await app($0)) }
        var answers = await brewed.merging(await plugged) { $1 }
        for one in await tools + made + owned { answers[one.key] = one.answer }
        return answers
    }

    // MARK: one way for each

    /// The whole list of Homebrew comes here: not even a name leaves.
    private func homebrew(_ programs: [Program]) async -> [String: Answer] {
        var answers: [String: Answer] = [:]
        for (brew, own) in Dictionary(grouping: programs, by: { starter.find("brew", for: $0.file) }) {
            guard let brew else { continue }
            var list = await starter.run(brew, ["update", "--quiet"])
            if list.code == 0 { list = await starter.run(brew, ["outdated", "--json=v2", "--formula"], withErrors: false) }
            guard list.code == 0, let late = json(Data(list.said.joined(separator: "\n").utf8))?["formulae"] as? [[String: Any]] else { for one in own { answers[one.key] = .silent }; continue }
            var versions: [String: String] = [:]
            // One that was pinned stays as it is: someone asked for that. "shop/tap/name" is a name too.
            for note in late where note["pinned"] as? Bool != true { if let name = note["name"] as? String { versions[String(name.split(separator: "/").last ?? "")] = note["current_version"] as? String } }
            for one in own {
                guard let version = versions[one.name] ?? one.version else { answers[one.key] = .cantTell; continue }
                // From one series to the next, code may stop working: nobody is pushed there.
                let isOther = one.language.map { $0.series(version) != $0.series(one.version ?? "") } ?? false
                answers[one.key] = isOther ? .cantTell : .version(version)
            }
        }
        return answers
    }

    private func version(of one: Program) async -> Answer {
        guard one.canUpdate, let command = one.upgrade else { return .cantTell }
        switch one.installer {
        case .npm, .pnpm:
            // Asked by npm itself: some names have a shop of their own in its settings.
            guard let npm = starter.find("npm", for: one.file) ?? starter.find("pnpm", for: nil) else { return .cantTell }
            let text = await starter.run(npm, ["view", one.name, "version", "--json"], withErrors: false).said.joined(separator: "\n")
            if let version = text.wholeMatch(of: /\s*"([^"\s]+)"\s*/) { return .version(String(version.1)) }
            return text.contains("\"E404\"") ? .cantTell : .silent
        case .uv where one.language != nil:
            // uv holds a list, as old as itself: it can say that one is late, never that it is the last.
            guard let uv = starter.find("uv", for: nil), let own = one.version else { return .cantTell }
            let list = await starter.run(uv, ["python", "list", Language.python.series(own), "--only-downloads", "--output-format", "json"], withErrors: false).said.joined(separator: "\n")
            let all = (try? JSONSerialization.jsonObject(with: Data(list.utf8))) as? [[String: Any]] ?? []
            let last = all.filter { $0["implementation"] as? String == "cpython" && $0["variant"] as? String == "default" }.compactMap { $0["version"] as? String }.filter { Language.python.series($0) == Language.python.series(own) }.max { Newest.isNewer($1, than: $0) }
            return last.flatMap { Newest.isNewer($0, than: own) ? .version($0) : nil } ?? .cantTell
        case .uv, .pipx:
            return await read("https://pypi.org/pypi/\(one.name)/json") { (json($0)?["info"] as? [String: Any])?["version"] as? String }
        case .rust:
            let name = one.name.lowercased(), folder = name.count < 4 ? "\(name.count)" + (name.count == 3 ? "/\(name.prefix(1))" : "") : "\(name.prefix(2))/\(name.dropFirst(2).prefix(2))"
            return await read("https://index.crates.io/\(folder)/\(name)") { data in
                String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { json(Data($0.utf8)) }.filter { $0["yanked"] as? Bool != true }.compactMap { $0["vers"] as? String }.filter { !$0.contains("-") }.max { Newest.isNewer($1, than: $0) }
            }
        case .pip:
            let python = starter.root.appending(path: String(command.prefix { $0 != " " }))
            let list = await starter.run(python, ["-m", "pip", "list", "--user", "--outdated", "--format", "json", "--disable-pip-version-check", "--retries", "1"])
            // Offline, pip only warns, then says that nothing is late.
            guard list.code == 0, !list.said.contains(where: { $0.contains("Retrying (") }), let late = list.said.lazy.compactMap({ try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [[String: Any]] }).first else { return .silent }
            return .version(late.compactMap { $0["name"] as? String }.filter(one.commands.contains).sorted().joined(separator: " "))
        default: return .cantTell
        }
    }

    /// Its shop is a folder that Claude Code keeps here: it is refreshed, then read.
    private func plugins(_ all: [Gear]) async -> [String: Answer] {
        var answers: [String: Answer] = [:]
        guard !all.isEmpty, let claude = starter.find("claude", for: nil) else { return answers }
        for one in all { answers[one.key] = .silent }
        guard await starter.run(claude, ["plugin", "marketplace", "update"]).code == 0 else { return answers }
        let shops = file(starter.home.appending(path: ".claude/plugins/known_marketplaces.json")) ?? [:]
        for one in all {
            answers[one.key] = .cantTell
            let words = one.key.split(separator: " ").last?.split(separator: "@").map(String.init) ?? []
            guard words.count == 2, let folder = ((shops[words[1]] as? [String: Any])?["installLocation"] as? String).map({ URL(fileURLWithPath: $0) }),
                  let note = (file(folder.appending(path: ".claude-plugin/marketplace.json"))?["plugins"] as? [[String: Any]])?.first(where: { $0["name"] as? String == words[0] }) else { continue }
            let own = (note["source"] as? String).flatMap { file(folder.appending(path: $0 + "/.claude-plugin/plugin.json"))?["version"] as? String }
            if let version = own ?? note["version"] as? String { answers[one.key] = .version(version) }
        }
        return answers
    }

    /// Whether the repo it is in has something new. Its site is asked without a name or a password.
    private func skill(_ one: Gear) async -> Answer {
        var folder = one.file.resolvingSymlinksInPath()
        while !folder.appending(path: ".git").isThere { folder.deleteLastPathComponent(); if folder.path.count <= starter.home.path.count { return .cantTell } }
        guard let git = Repos.git.map({ URL(fileURLWithPath: $0) }) else { return .cantTell }
        func run(_ words: String...) async -> (said: [String], code: Int32?) { await starter.run(git, ["--no-optional-locks", "-c", "core.fsmonitor=false", "-C", folder.path] + words, adding: ["GIT_NO_LAZY_FETCH": "1"], withErrors: false) }
        guard let site = await run("remote", "get-url", "origin").said.first?.wholeMatch(of: /(?:https:\/\/|ssh:\/\/git@|git@)([\w.\-]+)[:\/]([\w.\/\-]+?)(?:\.git)?\/?/) else { return .cantTell }
        var last: String?
        let answer = await read("https://\(site.1)/\(site.2).git/info/refs?service=git-upload-pack") { data in String(decoding: data.prefix(2000), as: UTF8.self).firstMatch(of: /([0-9a-f]{40}) HEAD/).map { String($0.1) } }
        if case .version(let commit) = answer { last = commit }
        guard let last else { return answer }
        return .version(await run("cat-file", "-e", last).code == 0 ? "" : String(last.prefix(7)))
    }

    /// The App Store knows its own. Others publish a list of their versions, for Sparkle.
    private func app(_ one: AppItem) async -> Answer {
        let folder = URL(fileURLWithPath: one.path), info = Bundle(url: folder)?.infoDictionary ?? [:], system = ProcessInfo.processInfo.operatingSystemVersion
        func runs(_ least: String?) -> Bool { least.map { !Newest.isNewer($0, than: "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)") } ?? true }
        if folder.appending(path: "Contents/_MASReceipt/receipt").isThere, let id = info["CFBundleIdentifier"] as? String, id.wholeMatch(of: /[A-Za-z0-9.\-]+/) != nil {
            return await read("https://itunes.apple.com/lookup?entity=macSoftware&country=\(Locale.current.region?.identifier.lowercased() ?? "us")&bundleId=\(id)") { data in
                let note = (json(data)?["results"] as? [[String: Any]])?.first
                return runs(note?["minimumOsVersion"] as? String) ? note?["version"] as? String : one.version
            }
        }
        guard let feed = info["SUFeedURL"] as? String, feed.hasPrefix("https://") else { return .cantTell }
        return await read(feed) { data in
            // One list can hold trial versions too, in a channel of their own.
            String(decoding: data, as: UTF8.self).split(separator: "<item").dropFirst().filter { !$0.contains("<sparkle:channel>") && runs($0.firstMatch(of: /minimumSystemVersion(?:="|>)\s*([\d.]+)/).map { String($0.1) }) }
                .compactMap { ($0.firstMatch(of: /sparkle:shortVersionString(?:="|>)\s*([^"<\s]+)/) ?? $0.firstMatch(of: /sparkle:version(?:="|>)\s*([^"<\s]+)/)).map { String($0.1) } }.max { Newest.isNewer($1, than: $0) }
        }
    }

    // MARK: reading an answer

    private func read(_ address: String, _ version: (Data) -> String?) async -> Answer {
        guard let url = URL(string: address) else { return .cantTell }
        do { return try await ask(url).flatMap(version).map(Answer.version) ?? .cantTell } catch { return .silent }
    }
    private func json(_ data: Data) -> [String: Any]? { try? JSONSerialization.jsonObject(with: data) as? [String: Any] }
    private func file(_ file: URL) -> [String: Any]? { (try? Data(contentsOf: file)).flatMap(json) }
}

/// Asks when someone clicks, and remembers the answers.
@MainActor @Observable
final class UpdatesModel {
    private struct Saved: Codable { let date: Date; let newest: [String: Newest] }

    private(set) var isChecking = false
    /// For two seconds after a check, the button says what it found.
    private(set) var isAnswering = false
    @ObservationIgnored private var rest: Task<Void, Never>?
    /// The last time a site answered. Nil when nobody ever asked.
    private(set) var date: Date?
    /// What leaves this Mac, to read before the first time.
    var isAsking = false

    private let ai: AIModel, files: FilesModel, trash: Trash, file: URL?, ask: Updates.Ask
    /// `file` keeps the answers from one day to the next. Without one, nothing is kept.
    init(ai: AIModel, files: FilesModel, trash: Trash, file: URL?, ask: @escaping Updates.Ask = Updates.online) {
        (self.ai, self.files, self.trash, self.file, self.ask) = (ai, files, trash, file, ask)
        guard let file, let saved = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode(Saved.self, from: $0) }) else { return }
        (date, ai.newest) = (saved.date, saved.newest)
    }

    func click() { if date == nil { isAsking = true } else { Task { await check() } } }

    func check() async {
        guard !isChecking else { return }
        rest?.cancel()
        (isChecking, isAnswering) = (true, false)
        defer { isChecking = false }
        let programs = ai.programs ?? [], gear = ai.gear ?? [], apps = files.apps ?? [], now = Date.now
        let answers = await Updates(starter: ai.starter, ask: ask).all(programs, gear, apps), silent = answers.values.count { $0 == .silent }
        // Offline, what was known stays, with its date.
        guard answers.values.contains(where: { if case .version = $0 { true } else { false } }) || silent == 0 else { trash.refuse("Nobody answered. Is this Mac online?"); return }
        // On top of the others: the apps may not have been read yet.
        ai.newest = answers.reduce(into: ai.newest) { all, one in
            switch one.value {
            case .version(let version): all[one.key] = Newest(version: version, date: now)
            case .cantTell: all[one.key] = Newest(version: nil, date: now)
            case .silent: break
            }
        }
        date = now
        if let file, let data = try? JSONEncoder().encode(Saved(date: now, newest: ai.newest)) { try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try? data.write(to: file, options: .atomic) }
        let late = (programs as [any Updatable] + gear + apps).count { $0.newer(ai.newest) != nil }
        if silent > 0 { trash.refuse("\(silent == 1 ? "1 did" : "\(silent) did") not answer. The last answer stays, with its date.") }
        else {
            isAnswering = true
            rest = Task { try? await Task.sleep(for: .seconds(2.2)); if !Task.isCancelled { isAnswering = false } }
            AccessibilityNotification.Announcement(late == 0 ? "Up to date" : "\(late) to update").post()
        }
    }
}

/// What a page says of all it holds, and when a site last answered for it. Nil when none ever did.
func updateWords(_ all: [any Updatable], _ newest: [String: Newest]) -> (text: String, isFine: Bool, date: Date)? {
    let known = all.compactMap { newest[$0.key] }, late = all.count { $0.newer(newest) != nil }
    guard let date = known.map(\.date).max() else { return nil }
    if late > 0 { return ("\(late) to update", false, date) }
    let isFine = known.contains { $0.version != nil }
    return (isFine ? "Up to date" : "Can’t tell", isFine, date)
}

/// What the page of one thing says of its updates. Nil when nobody ever asked.
func updateWords(_ one: some Updatable, _ newest: [String: Newest]) -> String? {
    guard let known = newest[one.key] else { return nil }
    guard let version = known.version else { return "Can’t tell: nothing says which version is the last" }
    let day = ago(known.date, "Checked").lowercased()
    return version.isEmpty || one.newer(newest) == nil ? "Up to date, \(day)" : one.version == nil ? "\(version.split(separator: " ").joined(separator: ", ")), \(day)" : "\(version) is out, \(day)"
}
