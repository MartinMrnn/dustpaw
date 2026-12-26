import Foundation

/// One thing made for the AI tools.
struct Gear: Identifiable, Sendable {
    enum Kind: String, CaseIterable, Sendable { case skill = "Skill", plugin = "Plugin", connector = "Connector", agent = "Agent", instructions = "Instructions" }
    /// How a connector starts: the name of a site or of a program. Never its address or its arguments, they can hold a key.
    enum Start: Equatable, Sendable { case online(String?), here(String?) }
    /// What brought it, when it is not a file or a setting of its own. `tool`: it comes with the tool.
    enum Origin: Equatable, Sendable { case account, plugin(String), appExtension, tool }
    struct Reader: Equatable, Sendable {
        let tool: Tool
        /// The chat of the Claude app has its own connectors.
        var isApp = false
        var isOff = false
        var name: String { isApp ? "Claude app" : tool.rawValue }
    }

    let kind: Kind
    let name: String
    /// The real folder or file, or the link to one that is kept elsewhere. For a connector, the settings that name it.
    var file: URL
    var readers: [Reader]
    /// Nil when it is for every project.
    var project: String?
    /// What goes to the Trash, with the links that would lead nowhere. Empty when its tool has its own way.
    var items: [URL] = []
    /// What its tool needs to delete it, as for a command line tool.
    var command: String?
    var upgrade: String?, version: String?
    var about: String?
    var holds: String?
    var bytes: Int?
    /// What its tools read at the start of every conversation.
    var words: Int?
    /// Of the whole text.
    var lines = 0, length = 0, hash: Int?
    /// The folder of a link, or the program of a connector, is no longer there.
    var isGone = false
    var start: Start?
    var secrets = 0
    var settings: [URL] = []
    var uses: Int?, used: Date?
    var origin: Origin?
    /// What the Claude account holds is online: the last time this Mac knew.
    var seen: Date?

    var id: String { "\(file.path) \(project ?? "") \(name)" + (origin.map { " \($0)" } ?? "") }
    var tools: [Tool] { Tool.allCases.filter { tool in readers.contains { $0.tool == tool } } }
    /// What "Open" opens.
    var text: URL {
        let inside = ["SKILL.md", "agent.md"].map { file.appending(path: $0) }
        return inside.first { FileManager.default.fileExists(atPath: $0.path) } ?? file
    }
}

/// Finds what was made for the AI tools. It only reads.
struct Toolbox: Sendable {
    struct Found: Sendable {
        var gear: [Gear] = []
        /// Settings that were not understood.
        var unreadable: [URL] = []
        static func + (a: Found, b: Found) -> Found { Found(gear: a.gear + b.gear, unreadable: a.unreadable + b.unreadable) }
    }
    /// A folder or a file, and the tools that look there.
    private struct Shelf {
        let path: String, kind: Gear.Kind, tools: [Tool]
        init(_ path: String, _ kind: Gear.Kind, _ tools: Tool...) { (self.path, self.kind, self.tools) = (path, kind, tools) }
    }

    let home: URL
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home.resolvingSymlinksInPath() }

    private static let own = [
        Shelf(".claude/skills", .skill, .claude, .cursor), Shelf(".agents/skills", .skill, .codex, .cursor, .antigravity), Shelf(".codex/skills", .skill, .codex, .cursor),
        Shelf(".cursor/skills", .skill, .cursor), Shelf(".gemini/config/skills", .skill, .antigravity),
        Shelf(".claude/agents", .agent, .claude, .cursor), Shelf(".cursor/agents", .agent, .cursor), Shelf(".gemini/config/agents", .agent, .antigravity),
        Shelf(".claude/CLAUDE.md", .instructions, .claude), Shelf(".claude/rules", .instructions, .claude), Shelf(".codex/AGENTS.md", .instructions, .codex),
        Shelf(".gemini/GEMINI.md", .instructions, .antigravity), Shelf(".gemini/AGENTS.md", .instructions, .antigravity),
        Shelf(".gemini/config/GEMINI.md", .instructions, .antigravity), Shelf(".gemini/config/AGENTS.md", .instructions, .antigravity), Shelf(".gemini/config/rules", .instructions, .antigravity),
    ]
    private static let inProject = [
        Shelf(".claude/skills", .skill, .claude, .cursor), Shelf(".agents/skills", .skill, .codex, .cursor, .antigravity), Shelf(".codex/skills", .skill, .codex, .cursor), Shelf(".cursor/skills", .skill, .cursor),
        Shelf(".claude/agents", .agent, .claude, .cursor), Shelf(".cursor/agents", .agent, .cursor), Shelf(".agents/agents", .agent, .antigravity),
        Shelf("CLAUDE.md", .instructions, .claude), Shelf("CLAUDE.local.md", .instructions, .claude), Shelf(".claude/CLAUDE.md", .instructions, .claude), Shelf(".claude/rules", .instructions, .claude),
        Shelf("AGENTS.md", .instructions, .codex, .cursor, .antigravity), Shelf("GEMINI.md", .instructions, .antigravity),
        Shelf(".cursor/rules", .instructions, .cursor), Shelf(".agents/rules", .instructions, .antigravity),
    ]

    /// What works in every project.
    func own() -> Found {
        let policy = HomeScan.stopDownloads()
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, policy) }
        var found = Found(gear: gear(on: Self.own, in: home))
        // Claude Code counts what it uses. Nothing in its docs says so: without it, no date.
        let claude = home.appending(path: ".claude.json"), settings = json(claude) ?? [:]
        let uses = Self.uses(settings["skillUsage"])
        for index in found.gear.indices where found.gear[index].kind == .skill && found.gear[index].tools.contains(.claude) {
            (found.gear[index].uses, found.gear[index].used) = uses[found.gear[index].name] ?? (nil, nil)
        }
        found.gear += accountSkills(uses) + builtIn()
        let off = turnedOff(), plugins = plugins(Self.uses(settings["pluginUsage"]), off: off)
        found.gear += plugins.filter { $0.kind == .plugin }
        var servers = Found()
        for (path, reader) in [(".claude.json", Gear.Reader(tool: .claude)), (".codex/config.toml", .init(tool: .codex)), (".cursor/mcp.json", .init(tool: .cursor)), (".gemini/config/mcp_config.json", .init(tool: .antigravity)),
                               ("Library/Application Support/Claude/claude_desktop_config.json", .init(tool: .claude, isApp: true))] {
            servers = servers + connectors(in: home.appending(path: path), reader)
        }
        for index in servers.gear.indices where servers.gear[index].readers[0].tool == .cursor && off.contains("user-\(servers.gear[index].name)") { servers.gear[index].readers[0].isOff = true }
        servers.gear += plugins.filter { $0.kind == .connector } + extensions() + account(settings["claudeAiMcpEverConnected"] as? [String] ?? [])
        for (path, project) in settings["projects"] as? [String: [String: Any]] ?? [:] {
            servers.gear += connectors(project["mcpServers"], in: claude, Gear.Reader(tool: .claude), project: (path as NSString).lastPathComponent)
        }
        return found + Found(gear: Self.merged(servers.gear), unreadable: servers.unreadable)
    }

    /// What works in one project only. A link to something of `own` is not a second one.
    func projects(_ folders: [URL], besides own: Found) -> Found {
        let policy = HomeScan.stopDownloads()
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, policy) }
        let known = Set(own.gear.filter { $0.kind != .connector }.map { $0.file.resolvingSymlinksInPath().path })
        return folders.map { $0.resolvingSymlinksInPath() }.filter { $0 != home }.reduce(Found()) { found, folder in
            let name = folder.lastPathComponent
            var here = gear(on: Self.inProject, in: folder, project: name).filter { !known.contains($0.file.resolvingSymlinksInPath().path) }
            // Claude Code reads AGENTS.md when there is no CLAUDE.md.
            if !here.contains(where: { $0.file.lastPathComponent == "CLAUDE.md" }), let index = here.firstIndex(where: { $0.file.lastPathComponent == "AGENTS.md" }) { here[index].readers.insert(.init(tool: .claude), at: 0) }
            let servers = [(".mcp.json", Tool.claude), (".codex/config.toml", .codex), (".cursor/mcp.json", .cursor), (".agents/mcp_config.json", .antigravity)]
                .reduce(Found()) { $0 + connectors(in: folder.appending(path: $1.0), .init(tool: $1.1), project: name) }
            return found + Found(gear: here + Self.merged(servers.gear), unreadable: servers.unreadable)
        }
    }

    // MARK: folders and files

    /// One for each real folder, whatever the links to it.
    private func gear(on shelves: [Shelf], in root: URL, project: String? = nil) -> [Gear] {
        var found: [String: Gear] = [:]
        for shelf in shelves {
            for item in items(on: shelf, in: root) {
                let real = item.resolvingSymlinksInPath(), isGone = !FileManager.default.fileExists(atPath: item.path), key = isGone ? item.path : real.path
                var one = found[key] ?? read(isGone ? item : real, shelf, as: item, project: project)
                one.isGone = isGone
                // Two tools can share a whole folder through a link.
                if !one.items.contains(item) { one.items.append(item) }
                for tool in shelf.tools where !one.tools.contains(tool) { one.readers.append(.init(tool: tool)) }
                // The real one first: the others are links to it.
                if item.path == real.path { one.file = real }
                found[key] = one
            }
        }
        return found.values.map { one in
            var one = one
            one.readers.sort { Tool.allCases.firstIndex(of: $0.tool)! < Tool.allCases.firstIndex(of: $1.tool)! }
            // Codex only reads the names of the skills.
            if one.kind == .skill, one.tools == [.codex] { one.words = nil }
            return one
        }
    }

    private func items(on shelf: Shelf, in root: URL) -> [URL] {
        let place = root.appending(path: shelf.path), files = FileManager.default
        if shelf.path.hasSuffix(".md") {
            let file = place.deletingLastPathComponent().resolvingSymlinksInPath().appending(path: place.lastPathComponent)
            return file.isThere ? [file] : []
        }
        let folder = place.resolvingSymlinksInPath()
        return ((try? files.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted().map { folder.appending(path: $0) }.filter { item in
            func holds(_ name: String) -> Bool { files.fileExists(atPath: item.appending(path: name).path) }
            let isText = ["md", "mdc"].contains(item.pathExtension.lowercased())
            switch shelf.kind {
            case .skill: return holds("SKILL.md") || !files.fileExists(atPath: item.path)
            case .agent: return isText || holds("agent.md")
            default: return isText
            }
        }
    }

    private func read(_ real: URL, _ shelf: Shelf, as item: URL, project: String?) -> Gear {
        let name = shelf.kind == .agent ? item.deletingPathExtension().lastPathComponent : item.lastPathComponent
        var one = Gear(kind: shelf.kind, name: name, file: item, readers: [], project: project)
        guard let text = try? String(contentsOf: one.text, encoding: .utf8) else { return one }
        let header = Self.header(text)
        one.about = header["description"]
        one.bytes = HomeScan.weight(of: real)
        one.length = text.utf8.count
        one.lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count - (text.last?.isNewline == true ? 1 : 0)
        one.hash = text.hashValue
        switch shelf.kind {
        case .skill where header["disable-model-invocation"] != "true": one.words = one.about.map(Self.words)
        // A rule can be for some files only.
        case .instructions where shelf.path.hasSuffix(".md"): one.words = Self.words(text)
        default: break
        }
        return one
    }

    private static func words(_ text: String) -> Int { text.split(whereSeparator: \.isWhitespace).count }

    /// The few settings on top of a skill or an agent.
    static func header(_ text: String) -> [String: String] {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return [:] }
        var header: [String: String] = [:], key: String?
        for line in lines.dropFirst() {
            if line.hasPrefix("---") { return header }
            if let match = line.firstMatch(of: /^([\w\-]+):\s*(.*)$/) {
                let value = match.2.trimmingCharacters(in: .whitespaces)
                key = String(match.1)
                header[key!] = value.wholeMatch(of: /[>|][+\-]?/) != nil ? "" : value.trimmingCharacters(in: ["\"", "'"])
            } else if let key {
                header[key] = [header[key] ?? "", line.trimmingCharacters(in: .whitespaces)].filter { !$0.isEmpty }.joined(separator: " ")
            }
        }
        return [:]
    }

    // MARK: what comes with a tool, an account or a plugin

    private func folders(in folder: URL) -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        return all.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
    }
    private static func changed(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
    private static func date(_ milliseconds: Any?) -> Date? { (milliseconds as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } }

    /// One line for each tool: nobody chose them.
    private func builtIn() -> [Gear] {
        [(".cursor/skills-cursor", Tool.cursor), (".codex/skills/.system", .codex), (".gemini/antigravity/builtin/skills", .antigravity)].compactMap { path, tool in
            let skills = items(on: Shelf(path, .skill, tool), in: home).count, folder = home.appending(path: path)
            return skills == 0 ? nil : Gear(kind: .skill, name: "Built into \(tool.rawValue)", file: folder, readers: [.init(tool: tool)], holds: count(skills, "skill"), bytes: HomeScan.weight(of: folder), origin: .tool)
        }
    }

    /// The skills of the Claude account, which Claude Code copies here.
    private func accountSkills(_ uses: [String: (Int?, Date?)]) -> [Gear] {
        let accounts = folders(in: home.appending(path: ".claude/skills/synced")).sorted { Self.changed($0) > Self.changed($1) }
        var names = Set<String>()
        return accounts.flatMap { gear(on: [Shelf(".claude/skills/synced/\($0.lastPathComponent)", .skill, .claude)], in: home) }.filter { names.insert($0.name).inserted }.map { one in
            var one = one
            (one.origin, one.items) = (.account, [])
            (one.uses, one.used) = uses["anthropic-skills:\(one.name)"] ?? (nil, nil)
            return one
        }
    }

    private static func uses(_ counters: Any?) -> [String: (Int?, Date?)] {
        (counters as? [String: [String: Any]] ?? [:]).compactMapValues { counter in
            guard let count = counter["usageCount"] as? Int, let last = counter["lastUsedAt"] as? Double, last > 0 else { return nil }
            return (count, Date(timeIntervalSince1970: last / 1000))
        }
    }

    /// The plugins of each tool, and the connectors they bring.
    private func plugins(_ uses: [String: (Int?, Date?)], off: Set<String>) -> [Gear] {
        let installed = json(home.appending(path: ".claude/plugins/installed_plugins.json"))?["plugins"] as? [String: [[String: Any]]] ?? [:]
        let enabled = json(home.appending(path: ".claude/settings.json"))?["enabledPlugins"] as? [String: Any] ?? [:]
        var found = installed.flatMap { key, places -> [Gear] in
            guard let folder = places.lazy.compactMap({ $0["installPath"] as? String }).map({ URL(fileURLWithPath: $0).resolvingSymlinksInPath() }).first(where: \.isThere) else { return [] }
            var all = plugin(String(key.prefix { $0 != "@" }), in: folder, [.init(tool: .claude, isOff: enabled[key] as? Bool == false)], uses[key])
            // One that a project asks for is a file of that project.
            if places.allSatisfy({ $0["scope"] as? String == "user" }), let index = all.firstIndex(where: { $0.kind == .plugin }) {
                (all[index].command, all[index].upgrade) = (Programs.command("claude plugin uninstall --scope user", [key]), Programs.command("claude plugin update --scope user", [key]))
                all[index].version = places[0]["version"] as? String
            }
            return all
        }
        // Those of the Claude account. Two accounts can have the same one.
        let lists = folders(in: claudeApp.appending(path: "local-agent-mode-sessions")).flatMap(folders).map { $0.appending(path: "rpm/manifest.json") }.sorted { Self.changed($0) > Self.changed($1) }
        var known = Set<String>()
        for list in lists {
            let settings = json(list) ?? [:]
            for id in (settings["plugins"] as? [[String: Any]] ?? []).compactMap({ $0["id"] as? String }) where !id.contains("/") && known.insert(id).inserted {
                let folder = list.deletingLastPathComponent().appending(path: id)
                guard folder.isThere else { continue }
                let name = manifest(of: folder)["name"] as? String ?? id
                found += plugin(name, in: folder, Self.inClaude, uses["\(name)@synced"], seen: Self.date(settings["lastUpdated"]) ?? Self.changed(list))
            }
        }
        // <shop>/<plugin>/<version>
        func cached(_ path: String) -> [(id: String, name: String, folder: URL)] {
            folders(in: home.appending(path: path)).flatMap { shop in
                folders(in: shop).compactMap { plugin in
                    folders(in: plugin).max { Self.changed($0) < Self.changed($1) }.map { ("\(plugin.lastPathComponent)@\(shop.lastPathComponent)", plugin.lastPathComponent, $0) }
                }
            }
        }
        for one in cached(".cursor/plugins/cache") { found += plugin(one.name, in: one.folder, [.init(tool: .cursor)], off: off) }
        let codex = (try? String(contentsOf: home.appending(path: ".codex/config.toml"), encoding: .utf8)).map { Self.tables("plugins", toml: $0) } ?? [:]
        for one in cached(".codex/plugins/cache") {
            guard let settings = codex[one.id] else { continue }
            found += plugin(one.name, in: one.folder, [.init(tool: .codex, isOff: settings["enabled"] as? Bool == false)])
        }
        for folder in folders(in: home.appending(path: ".gemini/config/plugins")) { found += plugin(folder.lastPathComponent, in: folder, [.init(tool: .antigravity)]) }
        return found
    }

    private func manifest(of plugin: URL) -> [String: Any] {
        [".claude-plugin/", ".cursor-plugin/", ".codex-plugin/", ""].lazy.compactMap { json(plugin.appending(path: $0 + "plugin.json")) }.first ?? [:]
    }

    /// `seen` when it comes from the Claude account.
    private func plugin(_ name: String, in folder: URL, _ readers: [Gear.Reader], _ uses: (Int?, Date?)? = nil, seen: Date? = nil, off: Set<String> = []) -> [Gear] {
        let isOff = readers.allSatisfy(\.isOff), manifest = manifest(of: folder)
        let inside = [Shelf("skills", .skill, .claude), Shelf("agents", .agent, .claude), Shelf("commands", .instructions, .claude)].map { shelf in (shelf, items(on: shelf, in: folder)) }
        let settings = [".mcp.json", "mcp.json", "mcp_config.json"].map { folder.appending(path: $0) }.first(where: \.isThere)
        // Some plugins name their connectors without a word around them.
        let servers = settings.flatMap(json).map { $0["mcpServers"] ?? $0 } ?? manifest["mcpServers"]
        let connectors = connectors(servers, in: settings ?? folder, readers[0], project: nil).map { connector in
            var connector = connector
            let isOff = isOff || connector.readers[0].isOff || off.contains("plugin-\(name)-\(connector.name)")
            connector.readers = readers.map { .init(tool: $0.tool, isApp: $0.isApp, isOff: isOff) }
            (connector.origin, connector.seen) = (.plugin(name), seen)
            return connector
        }
        var one = Gear(kind: .plugin, name: name, file: folder, readers: readers)
        one.about = manifest["description"] as? String
        one.holds = (zip(["skill", "agent", "command"], inside).map { ($0, $1.1.count) } + [("connector", connectors.count)]).filter { $0.1 > 0 }.map { count($0.1, $0.0) }.joined(separator: ", ")
        one.bytes = HomeScan.weight(of: folder)
        if !isOff {
            let texts = inside.flatMap { shelf, items in items.map { shelf.kind == .skill ? $0.appending(path: "SKILL.md") : $0 } }.compactMap { try? String(contentsOf: $0, encoding: .utf8) }
            one.words = texts.map(Self.header).filter { $0["disable-model-invocation"] != "true" }.compactMap { $0["description"] }.map(Self.words).reduce(0, +)
        }
        (one.uses, one.used) = uses ?? (nil, nil)
        (one.origin, one.seen) = (seen == nil ? nil : .account, seen)
        return [one] + connectors
    }

    // MARK: connectors

    private var claudeApp: URL { home.appending(path: "Library/Application Support/Claude") }
    private static let inClaude = [Gear.Reader(tool: .claude), Gear.Reader(tool: .claude, isApp: true)]

    /// The connectors turned off in Grok Build: "user-notes", "plugin-maps-maps". Only this key: others hold tokens.
    private func turnedOff() -> Set<String> {
        let text = try? Database(Conversations(home: home).cursorFile).rows("select value from ItemTable where key = 'cursor/disabledGlobalMcpServers'").first?[0]
        return Set(text.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String] ?? [])
    }

    /// The connectors of the Claude account, as the last session of each account had them. `ever`: the names Claude Code never forgets.
    private func account(_ ever: [String]) -> [Gear] {
        let places = ["claude-code-sessions", "local-agent-mode-sessions"].flatMap { folders(in: claudeApp.appending(path: $0)) }.flatMap(folders)
        let last = Dictionary(grouping: places) { $0.pathComponents.suffix(2) }.values.compactMap { places -> (seen: Date, folder: URL, servers: [[String: Any]])? in
            let files = places.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] }
                .filter { $0.lastPathComponent.hasPrefix("local_") && $0.pathExtension == "json" }.map { ($0, Self.changed($0)) }.sorted { $0.1 > $1.1 }
            // shortcut: the last five, they can weigh 1 MB each; more if the newest ones ever come without a list
            return files.prefix(5).lazy.compactMap { file, changed in
                json(file).flatMap { session in (session["remoteMcpServersConfig"] as? [[String: Any]]).map { (Self.date(session["lastActivityAt"]) ?? changed, places[0], $0) } }
            }.first
        }.sorted { $0.seen > $1.seen }
        var found: [Gear] = []
        for (seen, folder, servers) in last {
            for server in servers {
                guard let name = server["name"] as? String else { continue }
                var one = connector(name, server.filter { $0.key == "url" }, in: folder, Self.inClaude[0], project: nil)
                (one.readers, one.origin, one.seen) = (Self.inClaude, .account, seen)
                if !found.contains(where: { $0.name == name && ($0.start == one.start || $0.file == folder) }) { found.append(one) }
            }
        }
        for name in ever.map({ $0.replacing("claude.ai ", with: "") }) where !found.contains(where: { $0.name.lowercased() == name.lowercased() }) {
            found.append(Gear(kind: .connector, name: name, file: home.appending(path: ".claude.json"), readers: [Self.inClaude[0]], origin: .account))
        }
        return found
    }

    /// The extensions of the Claude app: a connector in a folder.
    private func extensions() -> [Gear] {
        folders(in: claudeApp.appending(path: "Claude Extensions")).compactMap { folder in
            guard let manifest = json(folder.appending(path: "manifest.json")) else { return nil }
            let name = manifest["display_name"] as? String ?? manifest["name"] as? String ?? folder.lastPathComponent
            var one = connector(name, (manifest["server"] as? [String: Any])?["mcp_config"] as? [String: Any] ?? [:], in: folder, Self.inClaude[1], project: nil)
            one.readers[0].isOff = json(claudeApp.appending(path: "Claude Extensions Settings/\(folder.lastPathComponent).json"))?["isEnabled"] as? Bool == false
            (one.about, one.bytes, one.origin) = (manifest["description"] as? String, HomeScan.weight(of: folder), .appExtension)
            return one
        }
    }

    private func connectors(in file: URL, _ reader: Gear.Reader, project: String? = nil) -> Found {
        guard let data = try? Data(contentsOf: file), !data.isEmpty else { return Found() }
        if file.pathExtension == "toml" { return Found(gear: connectors(Self.tables("mcp_servers", toml: String(decoding: data, as: UTF8.self)), in: file, reader, project: project)) }
        guard let settings = json(file) else { return Found(unreadable: [file]) }
        return Found(gear: connectors(settings["mcpServers"], in: file, reader, project: project))
    }

    private func connectors(_ servers: Any?, in file: URL, _ reader: Gear.Reader, project: String?) -> [Gear] {
        (servers as? [String: Any] ?? [:]).compactMap { name, server in (server as? [String: Any]).map { connector(name, $0, in: file, reader, project: project) } }
    }

    /// These settings hold keys and passwords. What is not kept here is never seen again: only names and a count leave this function.
    private func connector(_ name: String, _ server: [String: Any], in file: URL, _ reader: Gear.Reader, project: String?) -> Gear {
        var reader = reader
        reader.isOff = server["enabled"] as? Bool == false || server["disabled"] as? Bool == true
        var one = Gear(kind: .connector, name: name, file: file, readers: [reader], project: project, settings: [file])
        one.secrets = ["env", "headers", "http_headers", "env_http_headers"].reduce(0) { $0 + ((server[$1] as? [String: Any])?.count ?? 0) }
        if let address = ["url", "serverUrl", "httpUrl"].lazy.compactMap({ server[$0] as? String }).first {
            let parts = URLComponents(string: address), labels = parts?.host?.split(separator: ".") ?? []
            if parts?.user != nil || parts?.password != nil || parts?.query != nil { one.secrets += 1 }
            // Some services put a key in the name of the site.
            let host = labels.contains { $0.count > 20 } ? labels.suffix(2) : labels[...]
            one.start = .online(host.isEmpty ? nil : host.joined(separator: "."))
        } else if let command = server["command"] as? String {
            let isPath = command.hasPrefix("/"), isThere = isPath && FileManager.default.fileExists(atPath: command)
            // Some people write the arguments here too.
            let program = ((isThere ? command : String(command.prefix { !$0.isWhitespace })) as NSString).lastPathComponent
            one.start = .here(program.isEmpty || program.contains("=") ? nil : program)
            one.isGone = isPath && !isThere && !command.contains(where: \.isWhitespace)
        }
        return one
    }

    /// The same connector in several tools is one line. One that comes with a plugin leaves with it.
    private static func merged(_ gear: [Gear]) -> [Gear] {
        gear.reduce(into: []) { found, one in
            if let index = found.firstIndex(where: { $0.name == one.name && $0.project == one.project && $0.start == one.start && $0.secrets == one.secrets && $0.origin == nil && one.origin == nil }) {
                found[index].readers += one.readers
                found[index].settings += one.settings.filter { !found[index].settings.contains($0) }
            } else { found.append(one) }
        }
    }

    private func json(_ file: URL) -> [String: Any]? {
        (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0, options: .json5Allowed) } as? [String: Any]
    }

    /// shortcut: the tables Codex itself writes, not all of TOML; a real reader if people write theirs another way
    static func tables(_ kind: String, toml: String) -> [String: [String: Any]] {
        var tables: [String: [String: Any]] = [:], name: String?, part: String?
        for line in toml.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("[") {
                let table = line.firstMatch(of: /^\[\s*(\w+)\.("[^"]+"|'[^']+'|[\w\-]+)(?:\.([\w\-]+))?\s*\]/).flatMap { $0.1 == kind ? $0 : nil }
                (name, part) = (table.map { $0.2.trimmingCharacters(in: ["\"", "'"]) }, table?.3.map(String.init))
                if let name, tables[name] == nil { tables[name] = [:] }
            } else if let name, let pair = line.firstMatch(of: /^["']?([\w\-]+)["']?\s*=\s*(.*)$/) {
                let key = String(pair.1), value = pair.2
                if let part {
                    let known = tables[name]?[part] as? [String: Any] ?? [:]
                    tables[name]?[part] = known.merging([key: true]) { $1 }
                } else if value.hasPrefix("{") {
                    tables[name]?[key] = Dictionary(value.matches(of: /["']?([\w\-]+)["']?\s*=\s*(?:"(?:[^"\\]|\\.)*"|'[^']*')/).map { (String($0.1), true as Any) }) { $1 }
                } else if let text = value.firstMatch(of: /^(?:"((?:[^"\\]|\\.)*)"|'([^']*)')/) {
                    tables[name]?[key] = text.2.map(String.init) ?? String((text.1 ?? "").replacing(/\\(.)/) { $0.1 })
                } else if value.hasPrefix("true") || value.hasPrefix("false") {
                    tables[name]?[key] = value.hasPrefix("true")
                }
            }
        }
        return tables
    }
}

extension URL {
    /// Also when it is a link that leads nowhere.
    var isThere: Bool { (try? FileManager.default.attributesOfItem(atPath: path)) != nil }
}

// MARK: worth a look

extension Gear {
    enum Signal: Equatable { case twoVersions(Gear.ID), unused(Date), folderGone, programGone, tooLong(Int), tooBig(Int) }

    /// Only what the disk can prove.
    func signal(among all: [Gear], now: Date = .now) -> Signal? {
        switch kind {
        case .skill, .plugin:
            if isGone { return .folderGone }
            // In a project, another version is on purpose.
            if kind == .skill, project == nil, origin == nil, hash != nil, let other = all.first(where: { $0.kind == .skill && $0.project == nil && $0.origin == nil && $0.name == name && $0.hash != nil && $0.hash != hash }) { return .twoVersions(other.id) }
            if words != nil, let used, let limit = Calendar.current.date(byAdding: .day, value: -90, to: now), used < limit { return .unused(used) }
        case .connector: if isGone { return .programGone }
        case .instructions:
            if isGone { return .folderGone }
            if words != nil, tools.contains(.claude), lines > 200 { return .tooLong(lines) }
            if words != nil, tools.contains(.codex), length > 32 * 1024 { return .tooBig(length) }
        case .agent: if isGone { return .folderGone }
        }
        return nil
    }
}
