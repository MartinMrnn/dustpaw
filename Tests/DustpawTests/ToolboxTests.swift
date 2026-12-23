import Foundation
import SQLite3
import Testing
@testable import Dustpaw

/// A made-up home folder, gone at the end of its test.
private final class Home {
    let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "dustpaw-\(UUID())")
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    func write(_ path: String, _ text: String) throws {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }
    func skill(_ path: String, _ about: String = "How we write.") throws { try write(path + "/SKILL.md", "---\nname: x\ndescription: \(about)\n---\nText") }
    func link(_ path: String, to target: String) throws {
        let link = url.appending(path: path)
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url.appending(path: target))
    }
    func database(_ path: String, _ sql: String) throws {
        try write(path, "")
        var handle: OpaquePointer?
        #expect(sqlite3_open(url.appending(path: path).path, &handle) == SQLITE_OK && sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(handle)
    }
    var own: Toolbox.Found { Toolbox(home: url).own() }
    func one(_ name: String) throws -> Gear { try #require(own.gear.first { $0.name == name }) }
}

@Test func eachFolderSaysWhoReadsIt() throws {
    let home = try Home()
    try home.skill(".claude/skills/a"); try home.skill(".agents/skills/b"); try home.skill(".codex/skills/c"); try home.skill(".cursor/skills/d"); try home.skill(".gemini/config/skills/e")
    try home.skill(".codex/skills/.system/theirs"); try home.write(".claude/skills/synced/note.txt", "x")
    try home.write(".claude/agents/reader.md", "---\ndescription: Reads.\n---\n"); try home.write(".gemini/config/agents/checker/agent.md", "x")
    try home.write(".claude/CLAUDE.md", "one two\nthree\n"); try home.write(".codex/AGENTS.md", "x"); try home.write(".claude/rules/tests.md", "x")
    let theirs = try home.one("Built into Codex")
    #expect(theirs.holds == "1 skill" && theirs.tools == [.codex] && theirs.items.isEmpty && theirs.signal(among: home.own.gear) == nil, "one line for all that a tool brings")
    let tools = Dictionary(uniqueKeysWithValues: home.own.gear.filter { $0.origin == nil }.map { ($0.name, $0.tools) })
    #expect(tools == ["a": [.claude, .cursor], "b": [.codex, .cursor, .antigravity], "c": [.codex, .cursor], "d": [.cursor], "e": [.antigravity],
                      "reader": [.claude, .cursor], "checker": [.antigravity], "CLAUDE.md": [.claude], "AGENTS.md": [.codex], "tests.md": [.claude]])
    let claude = try home.one("CLAUDE.md")
    #expect(claude.words == 3 && claude.lines == 2)
    #expect(try home.one("a").words == 3 && home.one("a").about == "How we write.")
    #expect(try home.one("tests.md").words == nil, "a rule can be for some files only")
}

@Test func oneLineForEachRealFolder() throws {
    let home = try Home()
    try home.skill(".agents/skills/shared"); try home.link(".claude/skills/shared", to: ".agents/skills/shared")
    try home.skill("Developer/kit/mine"); try home.link(".claude/skills/mine", to: "Developer/kit/mine")
    try home.link(".claude/skills/lost", to: "Developer/gone")
    #expect(home.own.gear.count == 3)
    let shared = try home.one("shared"), mine = try home.one("mine"), lost = try home.one("lost")
    #expect(shared.tools == Tool.allCases && shared.file.path.hasSuffix(".agents/skills/shared") && shared.items.count == 2, "its link leaves with it")
    #expect(mine.items.map(\.lastPathComponent) == ["mine"] && mine.items[0].path.contains(".claude/skills") && mine.bytes ?? 0 > 0, "only the link leaves")
    #expect(lost.isGone && lost.bytes == nil && lost.items.count == 1 && lost.signal(among: []) == .folderGone)
}

@Test func aFolderOfSkillsCanBeALink() throws {
    let home = try Home()
    try home.skill(".agents/skills/shared"); try home.link(".claude/skills", to: ".agents/skills")
    let shared = try home.one("shared")
    #expect(home.own.gear.count == 1 && shared.tools == Tool.allCases && shared.items.map(\.path) == [shared.file.path], "one folder, moved once")
}

@Test func aDescriptionCanTakeSeveralLines() {
    #expect(Toolbox.header("---\nname: \"a\"\ndescription: >-\n  One\n  two.\ntools:\n  - x\n---\nbody: no") == ["name": "a", "description": "One two.", "tools": "- x"])
    #expect(Toolbox.header("---\ndescription: One: two\r\n---").values.first == "One: two")
    #expect(Toolbox.header("# Title").isEmpty && Toolbox.header("---\nname: never closed").isEmpty && Toolbox.header("").isEmpty)
}

@Test func claudeCodeCountsWhatItUses() throws {
    let home = try Home()
    try home.skill(".claude/skills/a"); try home.skill(".agents/skills/b"); try home.write(".claude/skills/manual/SKILL.md", "---\ndescription: x\ndisable-model-invocation: true\n---")
    try home.skill("kit/skills/s", "Four words right here"); try home.write("kit/commands/c.md", "x"); try home.write("kit/.claude-plugin/plugin.json", #"{"description":"A kit."}"#)
    try home.write(".claude/plugins/installed_plugins.json", #"{"version":2,"plugins":{"kit@shop":[{"scope":"user","installPath":"\#(home.url.path)/kit"}],"gone@shop":[{"installPath":"/nowhere"}]}}"#)
    try home.write(".claude.json", #"{"skillUsage":{"a":{"usageCount":31,"lastUsedAt":1766000000000},"b":{"usageCount":9,"lastUsedAt":1766000000000}},"pluginUsage":{"kit@shop":{"usageCount":2,"lastUsedAt":1766000000000}}}"#)
    let a = try home.one("a"), kit = try home.one("kit")
    #expect(a.uses == 31 && a.used == Date(timeIntervalSince1970: 1_766_000_000))
    #expect(try home.one("b").uses == nil && home.one("manual").words == nil, "Claude Code does not read .agents")
    #expect(kit.uses == 2 && kit.about == "A kit." && kit.holds == "1 skill, 1 command" && kit.words == 4 && kit.items.isEmpty)
    try home.write(".claude/settings.json", #"{"enabledPlugins":{"kit@shop":false}}"#)
    #expect(try home.one("kit").readers == [.init(tool: .claude, isOff: true)] && home.one("kit").words == nil)
    try home.write(".claude.json", #"{"skillUsage":"changed"}"#)
    #expect(try home.one("a").used == nil, "the counter is not in the docs: it can go away")
}

@Test func aConnectorIsReadWithoutItsSecrets() throws {
    let home = try Home(), key = "hunter2"
    try home.write(".claude.json", #"""
        {"mcpServers":{"notes":{"type":"http","url":"https://mcp.example.com/mcp"},"inPath":{"url":"https://ada:\#(key)@mcp.example.com/\#(key)?token=\#(key)"},"inHost":{"url":"https://\#(key)\#(key)\#(key)\#(key).example.com"}},
        "projects":{"/Users/ada/shop-app":{"mcpServers":{"local":{"command":"npx","args":["--key","\#(key)"],"env":{"A":"\#(key)","B":"\#(key)"}}}}}}
        """#)
    try home.write(".cursor/mcp.json", #"{"mcpServers":{"notes":{"url":"https://mcp.example.com/mcp"},"headers":{"url":"https://maps.example.com","headers":{"Authorization":"\#(key)"}},"line":{"command":"npx\t--key \#(key)/\#(key)"},"before":{"command":"KEY=\#(key) npx"}, /* a note */ }}"#)
    try home.write(".codex/config.toml", """
        model = "x"
        [mcp_servers.library]
        command = "/nowhere/library-server"
        args = [
          "--key=\(key)",
        ]
        env = { TOKEN = "\(key)", OTHER = "a = \(key)" }
        [mcp_servers."with space"]
        url = "https://docs.example.com/\(key)"
        enabled = false
        bearer_token_env_var = "TOKEN"
        [mcp_servers."with space".http_headers]
        "X-Key" = "\(key)"
        [other]
        command = "no"
        """)
    try home.write(".gemini/config/mcp_config.json", #"{"mcpServers":{"calendar":{"serverUrl":"https://calendar.example.com","disabled":true}}}"#)
    try home.write("Library/Application Support/Claude/claude_desktop_config.json", #"{"mcpServers":{"notes":{"url":"https://mcp.example.com/mcp"}}}"#)
    let found = home.own, named = Dictionary(uniqueKeysWithValues: found.gear.map { ($0.name, $0) })
    #expect(found.unreadable.isEmpty && Set(named.keys) == ["notes", "inPath", "inHost", "local", "headers", "line", "before", "library", "with space", "calendar"])
    #expect(named["notes"]?.readers.map(\.name) == ["Claude Code", "Grok Build", "Claude app"] && named["notes"]?.settings.count == 3)
    #expect(named["inPath"]?.start == .online("mcp.example.com") && named["inPath"]?.secrets == 1 && named["inHost"]?.start == .online("example.com"))
    #expect(named["local"]?.start == .here("npx") && named["local"]?.secrets == 2 && named["local"]?.project == "shop-app")
    #expect(named["headers"]?.secrets == 1 && named["line"]?.start == .here("npx") && named["before"]?.start == .here(nil))
    #expect(named["library"]?.start == .here("library-server") && named["library"]?.secrets == 2 && named["library"]?.isGone == true && named["library"]?.signal(among: []) == .programGone)
    #expect(named["with space"]?.start == .online("docs.example.com") && named["with space"]?.secrets == 1 && named["with space"]?.readers == [.init(tool: .codex, isOff: true)])
    #expect(named["calendar"]?.readers == [.init(tool: .antigravity, isOff: true)] && found.gear.allSatisfy(\.items.isEmpty))
    var everything = ""
    dump(found, to: &everything)
    #expect(!everything.contains(key), "whatever is shown comes from here")
}

private let account = "Library/Application Support/Claude/claude-code-sessions/ada/home"

@Test func theAccountHasItsConnectors() throws {
    let home = try Home(), key = "hunter2"
    func session(_ path: String, _ day: Double, _ servers: String) throws {
        try home.write("\(path).json", #"{"title":"\#(key)","lastActivityAt":\#(day * 1000)\#(servers.isEmpty ? "" : #","remoteMcpServersConfig":[\#(servers)]"#)}"#)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: day)], ofItemAtPath: home.url.appending(path: "\(path).json").path)
    }
    try session("\(account)/local_1", 1_766_000_000, #"{"name":"Gone","url":"https://gone.example.com"}"#)
    try session("\(account)/local_2", 1_766_100_000, #"{"name":"Notes","url":"https://mcp.example.com/\#(key)?token=\#(key)","instructions":"\#(key)","tools":[{"name":"\#(key)"}]},{"name":"Maps","url":"https://maps.example.com"}"#)
    try session("\(account)/local_3", 1_766_200_000, "")
    try session("Library/Application Support/Claude/local-agent-mode-sessions/bob/work/local_4", 1_765_000_000, #"{"name":"Notes","url":"https://mcp.example.com"},{"name":"Mail","url":"https://mail.example.com"}"#)
    try home.write(".claude.json", #"{"claudeAiMcpEverConnected":["claude.ai notes","claude.ai Calendar"],"mcpServers":{"Calendar":{"command":"npx"}}}"#)
    let found = home.own.gear, named = Dictionary(uniqueKeysWithValues: found.filter { $0.origin == .account }.map { ($0.name, $0) })
    #expect(Set(named.keys) == ["Notes", "Maps", "Mail", "Calendar"], "the last list of each account that has one")
    let notes = try #require(named["Notes"]), calendar = try #require(named["Calendar"])
    #expect(notes.start == .online("mcp.example.com") && notes.secrets == 1 && notes.seen == Date(timeIntervalSince1970: 1_766_100_000) && notes.readers.map(\.name) == ["Claude Code", "Claude app"])
    #expect(calendar.seen == nil && calendar.start == nil && found.filter { $0.name == "Calendar" }.count == 2, "once connected, and maybe gone: not the one of the settings")
    #expect(Set(found.map(\.id)).count == found.count && notes.manager == "claude.ai")
    #expect(notes.facts(home: home.url).suffix(2).map(\.value) == ["Your Claude account", date(Date(timeIntervalSince1970: 1_766_100_000))])
    var everything = ""
    dump(found, to: &everything)
    #expect(!everything.contains(key))
}

@Test func theAccountHasItsSkills() throws {
    let home = try Home()
    try home.skill(".claude/skills/synced/ada_home/pdf", "Theirs"); try home.skill(".claude/skills/synced/ada_home/.staging/1/pdf"); try home.skill(".claude/skills/pdf", "Mine")
    try home.write(".claude.json", #"{"skillUsage":{"anthropic-skills:pdf":{"usageCount":4,"lastUsedAt":1766000000000}}}"#)
    let all = home.own.gear, theirs = try #require(all.first { $0.origin == .account })
    #expect(all.count == 2 && theirs.uses == 4 && theirs.items.isEmpty && theirs.manager == "claude.ai", "it would come back")
    #expect(all.allSatisfy { $0.signal(among: all, now: Date(timeIntervalSince1970: 1_766_000_000)) == nil }, "Claude Code tells them apart")
}

@Test func theClaudeAppHasItsExtensions() throws {
    let home = try Home(), app = "Library/Application Support/Claude", key = "hunter2"
    try home.write("\(app)/Claude Extensions/files/manifest.json", #"{"name":"files","display_name":"My files","description":"Reads files.","server":{"type":"node","mcp_config":{"command":"node","args":["${__dirname}/\#(key)"],"env":{"KEY":"\#(key)"}}}}"#)
    try home.write("\(app)/Claude Extensions Settings/files.json", #"{"isEnabled":false,"userConfig":{"key":"\#(key)"}}"#)
    try home.write("\(app)/Claude Extensions/plain/manifest.json", #"{"name":"plain"}"#); try home.write("\(app)/Claude Extensions/broken/manifest.json", "{")
    let files = try home.one("My files")
    #expect(files.readers.map(\.name) == ["Claude app"] && files.readers[0].isOff && files.start == .here("node") && files.secrets == 1 && files.about == "Reads files.")
    #expect(try home.one("plain").readers[0].isOff == false && home.own.gear.count == 2)
    var everything = ""
    dump(home.own, to: &everything)
    #expect(!everything.contains(key))
}

@Test func everyToolHasItsPlugins() throws {
    let home = try Home(), grok = ".cursor/plugins/cache/shop", codex = ".codex/plugins/cache/shop", rpm = "Library/Application Support/Claude/local-agent-mode-sessions/ada/home/rpm"
    try home.skill("\(grok)/maps/v1/skills/route"); try home.write("\(grok)/maps/v1/mcp.json", #"{"maps":{"url":"https://maps.example.com"}}"#); try home.write("\(grok)/maps/v1/.cursor-plugin/plugin.json", #"{"description":"Finds the way."}"#)
    try home.write("\(grok)/draw/v1/.cursor-plugin/plugin.json", #"{"mcpServers":{"draw":{"command":"npx"}}}"#); try home.write(".cursor/mcp.json", #"{"mcpServers":{"notes":{"command":"npx"},"other":{"command":"npx"}}}"#)
    try home.database("Library/Application Support/Cursor/User/globalStorage/state.vscdb", #"create table ItemTable (key text unique, value blob); insert into ItemTable values ('cursor/disabledGlobalMcpServers', '["user-notes","plugin-draw-draw"]')"#)
    try home.skill("\(codex)/pdf/1/skills/pdf"); try home.skill("\(codex)/left/1/skills/left"); try home.write(".codex/config.toml", "[plugins.\"pdf@shop\"]\nenabled = false\n[mcp_servers.docs]\ncommand = \"npx\"\n")
    try home.write(".codex/.tmp/plugins/plugins/catalogue/plugin.json", "{}"); try home.skill(".gemini/config/plugins/sheets/skills/sheets")
    try home.write("\(rpm)/manifest.json", #"{"lastUpdated":1766000000000,"plugins":[{"id":"plugin_1"},{"id":"plugin_gone"},{"id":"../../secret"}]}"#)
    try home.write("\(rpm)/plugin_1/.claude-plugin/plugin.json", #"{"name":"browser"}"#); try home.write("\(rpm)/plugin_1/.mcp.json", #"{"mcpServers":{"browser":{"command":"npx"}}}"#)
    let found = home.own.gear, plugins = Dictionary(uniqueKeysWithValues: found.filter { $0.kind == .plugin }.map { ($0.name, $0) }), connectors = Dictionary(uniqueKeysWithValues: found.filter { $0.kind == .connector }.map { ($0.name, $0) })
    #expect(plugins.mapValues { $0.readers.map(\.name) } == ["maps": ["Grok Build"], "draw": ["Grok Build"], "pdf": ["Codex"], "sheets": ["Antigravity"], "browser": ["Claude Code", "Claude app"]], "what a shop offers is not installed")
    #expect(plugins["maps"]?.holds == "1 skill, 1 connector" && plugins["maps"]?.about == "Finds the way." && plugins["pdf"]?.readers[0].isOff == true && plugins["browser"]?.seen != nil)
    #expect(connectors.mapValues { $0.readers[0].isOff } == ["maps": false, "draw": true, "notes": true, "other": false, "docs": false, "browser": false])
    #expect(connectors["maps"]?.origin == .plugin("maps") && connectors["maps"]?.start == .online("maps.example.com") && connectors["maps"]?.manager == "Grok Build" && connectors["browser"]?.manager == "the Claude app")
    #expect(connectors["maps"]?.facts(home: home.url).last?.value == "The maps plugin" && plugins["pdf"]?.manager == "Codex")
}

@Test func brokenSettingsDoNotHideTheRest() throws {
    let home = try Home()
    try home.write(".cursor/mcp.json", "{ not json"); try home.write(".gemini/config/mcp_config.json", ""); try home.skill(".claude/skills/a")
    #expect(home.own.gear.map(\.name) == ["a"] && home.own.unreadable.map(\.lastPathComponent) == ["mcp.json"], "an empty file holds nothing")
}

@Test func aProjectHasItsOwn() throws {
    let home = try Home()
    try home.skill(".claude/skills/everywhere"); try home.link("shop-app/.claude/skills/everywhere", to: ".claude/skills/everywhere")
    try home.skill("shop-app/.claude/skills/deploy"); try home.write("shop-app/CLAUDE.md", "x"); try home.link("shop-app/AGENTS.md", to: "shop-app/CLAUDE.md"); try home.write("shop-app/.cursor/rules/style.mdc", "x")
    try home.write("shop-app/.mcp.json", #"{"mcpServers":{"db":{"command":"npx"}}}"#); try home.write("dashboard/AGENTS.md", "x"); try home.write("dashboard/docs/CLAUDE.md", "x")
    let box = Toolbox(home: home.url), own = box.own(), folders = ["", "shop-app", "dashboard", "gone"].map { home.url.appending(path: $0) }
    let found = box.projects(folders, besides: own).gear.sorted { $0.id < $1.id }
    #expect(found.map { "\($0.project ?? "") \($0.name)" }.sorted() == ["dashboard AGENTS.md", "shop-app CLAUDE.md", "shop-app db", "shop-app deploy", "shop-app style.mdc"], "the root of each project, and nothing twice")
    #expect(found.first { $0.name == "AGENTS.md" }?.tools == Tool.allCases, "Claude Code reads it when there is no CLAUDE.md")
    #expect(found.first { $0.name == "CLAUDE.md" }?.tools == Tool.allCases && found.first { $0.name == "CLAUDE.md" }?.items.count == 2)
}

@Test func onlyWhatTheDiskCanProveIsWorthALook() throws {
    let home = try Home(), now = Date(timeIntervalSince1970: 1_766_000_000)
    try home.skill(".claude/skills/voice", "One"); try home.skill(".agents/skills/voice", "Two"); try home.skill(".claude/skills/same"); try home.skill(".agents/skills/same")
    let all = home.own.gear, voices = all.filter { $0.name == "voice" }
    #expect(voices.map { $0.signal(among: all) } == [.twoVersions(voices[1].id), .twoVersions(voices[0].id)] && all.filter { $0.name == "same" }.allSatisfy { $0.signal(among: all) == nil })
    try home.skill(".claude/skills/odd"); try home.skill(".agents/skills/odd")
    try Data([0xFF, 0xFE, 0xFF]).write(to: home.url.appending(path: ".agents/skills/odd/SKILL.md"))
    let odd = home.own.gear.filter { $0.name == "odd" }
    #expect(odd.count == 2 && odd.allSatisfy { $0.signal(among: odd) == nil }, "a text that was not read proves nothing")
    func skill(_ days: Double?, words: Int? = 3) -> Gear.Signal? {
        Gear(kind: .skill, name: "a", file: home.url, readers: [.init(tool: .claude)], words: words, used: days.map { now - $0 * 86400 }).signal(among: [], now: now)
    }
    #expect(skill(89) == nil && skill(nil) == nil && skill(200, words: nil) == nil, "never counted, or not read at the start")
    #expect(skill(91) == .unused(now - 91 * 86400))
    func text(_ tool: Tool, lines: Int = 1, length: Int = 1, words: Int? = 1) -> Gear.Signal? {
        Gear(kind: .instructions, name: "a", file: home.url, readers: [.init(tool: tool)], words: words, lines: lines, length: length).signal(among: [])
    }
    #expect(text(.claude, lines: 200) == nil && text(.claude, lines: 201) == .tooLong(201) && text(.claude, lines: 201, words: nil) == nil && text(.codex, lines: 201) == nil)
    #expect(text(.codex, length: 32768) == nil && text(.codex, length: 32769) == .tooBig(32769) && text(.claude, length: 32769) == nil)
}

@Test func theDetailOfATool() {
    let home = URL(fileURLWithPath: "/Users/ada"), at = { (path: String) in home.appending(path: path) }
    func values(_ gear: Gear) -> [String] { gear.facts(home: home).map { "\($0.name): \($0.value)" } }
    #expect(values(Gear(kind: .skill, name: "voice", file: at(".claude/skills/voice"), readers: [.init(tool: .claude), .init(tool: .cursor)], words: 35, uses: 14))
        == ["Works in: Claude Code\nGrok Build", "Used: 14 times by Claude Code", "Each chat: Its description, 35 words", "Where: .claude › skills"])
    #expect(values(Gear(kind: .skill, name: "voice", file: at(".agents/skills/voice"), readers: [.init(tool: .codex)]))[1] == "Used: Only Claude Code counts it")
    #expect(values(Gear(kind: .connector, name: "calendar", file: at(".codex/config.toml"), readers: [.init(tool: .codex, isOff: true)], start: .here("npx"), secrets: 1, settings: [at(".codex/config.toml"), at(".claude.json")]))
        == ["Works in: Codex, turned off", "Kind: MCP server", "Runs: On this Mac, with npx", "Private: 1 value, hidden here", "Set in: .codex › config.toml\n.claude.json"])
    #expect(values(Gear(kind: .instructions, name: "CLAUDE.md", file: at("Developer/shop-app/CLAUDE.md"), readers: [.init(tool: .claude)], project: "shop-app", words: 4900))
        == ["Works in: Claude Code", "For: shop-app", "Each chat: All of it, 4,900 words", "Where: Developer › shop-app"])
    let mine = Gear(kind: .skill, name: "voice", file: at(".claude/skills/voice"), readers: [.init(tool: .claude), .init(tool: .cursor)])
    let other = Gear(kind: .skill, name: "voice", file: at(".agents/skills/voice"), readers: [.init(tool: .codex), .init(tool: .cursor), .init(tool: .antigravity)])
    #expect(Gear.Signal.twoVersions(other.id).words(for: mine, among: [mine, other], home: home).text == "Codex and Antigravity read another “voice”, in .agents › skills. The two are not the same.")
}
