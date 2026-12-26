import Foundation
import SQLite3
import Testing
@testable import Dustpaw

/// A made-up home folder, gone at the end of its test.
private final class Home {
    let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "dustpaw-\(UUID())")
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult func write(_ path: String, _ text: String) throws -> URL {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        return file
    }
    /// Closed at the end, like the database of an app that is not running.
    func database(_ path: String, _ sql: String) throws {
        let file = try write(path, "")
        var handle: OpaquePointer?
        #expect(sqlite3_open(file.path, &handle) == SQLITE_OK)
        #expect(sqlite3_exec(handle, "pragma journal_mode = wal;" + sql, nil, nil, nil) == SQLITE_OK, "\(String(cString: sqlite3_errmsg(handle)))")
        sqlite3_close(handle)
    }
    @discardableResult func git(_ arguments: String..., in folder: String) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: try #require(Repos.git))
        process.arguments = ["-C", url.appending(path: folder).path, "-c", "user.name=Ada", "-c", "user.email=ada@example.com", "-c", "commit.gpgsign=false"] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
    func repo(_ path: String) throws {
        try write(path + "/notes.txt", "one\n")
        try git("init", "-q", "-b", "main", in: path)
        try git("add", ".", in: path)
        #expect(try git("commit", "-q", "-m", "Start", in: path) == 0)
    }
}

private let login = "11111111-2222-3333-4444-555555555555"
private func at(_ text: String) -> Date? { try? Date(text, strategy: .iso8601) }

@Test func claudeCodeConversations() throws {
    let home = try Home()
    try home.write(".claude/projects/-shop/\(login).jsonl", """
        {"type":"mode","sessionId":"\(login)"}
        {"type":"user","isMeta":true,"message":{"content":"A note from the tool"},"timestamp":"2026-12-20T09:12:00.000Z","cwd":"/Users/ada/shop-app"}
        {"type":"user","message":{"content":"<system-reminder>Added by the tool</system-reminder>After signing in, people go back to the login page."},"timestamp":"2026-12-20T09:12:01.000Z","cwd":"/Users/ada/shop-app"}
        {"type":"assistant","message":{"id":"m1","content":[{"type":"text","text":"Let me look."}]},"timestamp":"2026-12-20T09:12:05.000Z","cwd":"/Users/ada/shop-app"}
        {"type":"assistant","message":{"id":"m1","content":[{"type":"tool_use","name":"Read"}]},"timestamp":"2026-12-20T09:12:06.000Z","cwd":"/Users/ada/shop-app"}
        {"type":"user","toolUseResult":{},"message":{"content":[{"type":"tool_result","content":"…"}]},"timestamp":"2026-12-20T09:12:07.000Z","cwd":"/Users/ada/shop-app"}
        {"type":"custom-title","customTitle":"Login"}
        {"type":"custom-title","customTitle":"Fix the login redirect loop"}
        {"type":"assistant","message":{"id":"m2","content":[{"type":"text","text":"Fixed."}]},"timestamp":"2026-12-21T16:48:00.000Z","cwd":"/Users/ada/shop-app/.claude/worktrees/login"}
        not a line of JSON
        """)
    try home.write(".claude/projects/-shop/\(login)/subagents/agent-a1.jsonl", String(repeating: "x", count: 5000))
    let reader = Conversations(home: home.url), (found, unreadable) = reader.all()
    let one = try #require(found.first)
    #expect(found.count == 1 && unreadable.isEmpty, "a subagent is not a conversation")
    #expect(one.title == "Fix the login redirect loop" && one.project(home: home.url) == "shop-app")
    #expect(one.started == at("2026-12-20T09:12:00Z") && one.used == at("2026-12-21T16:48:00Z"))
    #expect(one.bytes > 5000 + 1000, "its subagents count in its size")
    #expect(reader.exchange(one) == Exchange(first: "After signing in, people go back to the login page.", messages: 3))
}

@Test func aConversationWithoutATitleTakesItsFirstWords() throws {
    let home = try Home()
    // Longer than what is read at first, on both sides: the folder is written once, at the start.
    let filler = String(repeating: #"{"type":"mode","mode":"\#(String(repeating: "x", count: 200))"}"# + "\n", count: 700)
    try home.write(".claude/projects/-a/a.jsonl", #"{"type": "user", "message": {"content": "<command-message>start</command-message>\n<command-name>/start</command-name>\n<command-args>#8</command-args>"},"timestamp":"2026-12-20T09:12:00.000Z","cwd":"/Users/ada/dashboard"}"# + "\n" + filler)
    try home.write(".claude/projects/-b/b.jsonl", "broken")
    let found = Conversations(home: home.url).all().found
    #expect(Set(found.map(\.title)) == ["/start #8", "Untitled conversation"])
    let start = try #require(found.first { $0.key == "a" }), broken = try #require(found.first { $0.key == "b" })
    #expect(start.folder == "/Users/ada/dashboard" && Conversations(home: home.url).exchange(start).messages == 1)
    #expect(Conversations(home: home.url).exchange(broken) == Exchange(), "no number rather than zero")
}

@Test func cursorAndCodexAndAntigravity() throws {
    let home = try Home(), cursor = "Library/Application Support/Cursor/User/globalStorage/state.vscdb"
    try home.database(cursor, """
        create table composerHeaders (composerId text, createdAt integer, lastUpdatedAt integer, isSubagent integer, value text);
        create table cursorDiskKV (key text, value blob);
        insert into composerHeaders values ('c1', 1765400000000, 1765500000000, 0, '{"name":"Set up the photo gallery","workspaceIdentifier":{"uri":{"fsPath":"/Users/ada/portfolio"}}}'), ('draft', 1765400000000, null, 0, '{}'), ('sub', 1765400000000, null, 1, '{}');
        insert into cursorDiskKV values ('bubbleId:c1:z', '{"type":1,"text":"Add a gallery page.","createdAt":"2025-12-10T20:20:00Z"}'), ('bubbleId:c1:a', '{"type":2,"text":"Done.","createdAt":"2025-12-10T20:21:00Z"}'), ('bubbleId:c1:b', '{"type":2,"text":"","createdAt":"2025-12-10T20:22:00Z"}'), ('bubbleId:sub:a', '{"type":1,"text":"x"}');
        """)
    let rollout = try home.write(".codex/sessions/r.jsonl", """
        {"timestamp":"2026-12-19T13:55:00Z","type":"event_msg","payload":{"type":"user_message","message":"Walk me through the billing tables."}}
        {"timestamp":"2026-12-19T13:56:00Z","type":"event_msg","payload":{"type":"agent_message","message":"Here they are."}}
        """)
    let threads = "create table threads (id text, title text, first_user_message text, cwd text, created_at integer, updated_at integer, rollout_path text, agent_role text);"
    try home.database(".codex/state_9.sqlite", threads)
    try home.database(".codex/state_10.sqlite", threads + "insert into threads values ('\(login)', '', 'Walk me through the billing tables.', '/Users/ada/shop-app', 1797688500, 1797690600, '\(rollout.path)', null);")
    try home.database(".gemini/antigravity/conversation_summaries.db", """
        create table conversation_summaries (conversation_id text, title text, preview text, workspace_uris text, last_modified_time datetime, parent_conversation_id text);
        insert into conversation_summaries values ('g1', '', 'These five emails feel cold.', '', '2026-12-17 11:06:00.123456+00:00', '');
        """)
    try home.write(".gemini/antigravity/brain/g1/.system_generated/logs/transcript.jsonl", """
        {"type":"USER_INPUT","content":"<USER_REQUEST>\\nMake them warmer.\\n</USER_REQUEST><ADDITIONAL_METADATA>x</ADDITIONAL_METADATA>","created_at":"2026-12-17T10:40:00Z"}
        {"type":"GENERIC","content":"x","created_at":"2026-12-17T10:40:10Z"}
        {"type":"PLANNER_RESPONSE","content":"Here you go.","created_at":"2026-12-17T10:41:00Z"}
        """)
    let globalStorage = home.url.appending(path: cursor).deletingLastPathComponent().path
    let before = try FileManager.default.contentsOfDirectory(atPath: globalStorage)
    let reader = Conversations(home: home.url), (found, unreadable) = reader.all()
    #expect(unreadable.isEmpty && found.map(\.tool) == [.codex, .antigravity, .cursor], "newest first, without the draft and the subagent")
    #expect(found.map(\.title) == ["Walk me through the billing tables.", "These five emails feel cold.", "Set up the photo gallery"])
    #expect(found.map { $0.project(home: home.url) } == ["shop-app", nil, "portfolio"])
    #expect(found.map(reader.exchange) == [
        Exchange(first: "Walk me through the billing tables.", messages: 2), Exchange(first: "Make them warmer.", messages: 2), Exchange(first: "Add a gallery page.", messages: 2)])
    #expect(found[1].started == at("2026-12-17T10:40:00Z") && found[1].used == at("2026-12-17T11:06:00Z"))
    #expect(try FileManager.default.contentsOfDirectory(atPath: globalStorage) == before, "nothing is written next to the database")
}

@Test func aConversationLeavesWhole() throws {
    let home = try Home()
    try home.write(".claude/projects/-shop/\(login).jsonl", #"{"type":"custom-title","customTitle":"Login"}"#)
    let reader = Conversations(home: home.url), one = try #require(reader.all().found.first)
    #expect(one.items.map(\.lastPathComponent) == ["\(login).jsonl"])
    try home.write(".claude/projects/-shop/\(login)/subagents/agent-a1.jsonl", "x")
    #expect(one.items.map(\.lastPathComponent) == ["\(login).jsonl", login])
    #expect(Tool.allCases.filter(\.ownsItsFiles) == [.claude, .codex], "the others keep an index that would still name it")
    // A session that runs, then one that ended without a word.
    try home.write(".claude/sessions/1.json", #"{"pid":\#(getpid()),"sessionId":"another"}"#)
    #expect(!reader.isOpen(one))
    try home.write(".claude/sessions/2.json", #"{"pid":\#(getpid()),"sessionId":"\#(login)"}"#)
    #expect(reader.isOpen(one))
    try home.write(".claude/sessions/2.json", #"{"pid":99999999,"sessionId":"\#(login)"}"#)
    #expect(!reader.isOpen(one))
}

@Test func codexForgetsAConversationWithoutItsFile() throws {
    let home = try Home(), packed = try home.write(".codex/sessions/packed.jsonl.zst", "x").path
    try home.database(".codex/state_5.sqlite", """
        create table threads (id text, title text, first_user_message text, cwd text, created_at integer, updated_at integer, rollout_path text, agent_role text);
        insert into threads values ('a', 'Gone', '', '', 1, 1, '/nowhere/r.jsonl', null), ('b', 'Packed', '', '', 1, 1, '\(packed.dropLast(4))', null);
        """)
    let found = Conversations(home: home.url).all().found
    #expect(found.map(\.title) == ["Packed"] && found.first?.file.path == packed)
}

@Test func aToolThatChangedDoesNotHideTheOthers() throws {
    let home = try Home()
    try home.database("Library/Application Support/Cursor/User/globalStorage/state.vscdb", "create table somethingElse (id text);")
    try home.write(".gemini/antigravity/conversation_summaries.db", "not a database")
    try home.write(".claude/projects/-a/a.jsonl", #"{"type":"custom-title","customTitle":"Still here"}"#)
    let (found, unreadable) = Conversations(home: home.url).all()
    #expect(found.map(\.title) == ["Still here"] && unreadable == [.cursor, .antigravity])
}

@Test(arguments: [
    ("/Users/ada/shop-app", "shop-app"), ("/Users/ada/shop-app/.claude/worktrees/login", "shop-app"), ("/Users/ada", nil), ("", nil),
    ("/Users/ada/Library/Application Support/Claude/scratch-workspaces/a/b", nil),
]) func aProjectIsNamedAfterItsFolder(path: String, name: String?) {
    let one = Conversation(tool: .claude, key: "", title: "", folder: path, started: nil, used: nil, bytes: 0, file: URL(fileURLWithPath: "/"))
    #expect(one.project(home: URL(fileURLWithPath: "/Users/ada")) == name)
}

@Test func onlyARealIdentifierGoesInALink() {
    #expect(Tool.claude.link(login)?.absoluteString == "claude://resume?session=\(login)")
    #expect(Tool.codex.link(login)?.absoluteString == "codex://threads/\(login)")
    #expect(Tool.claude.link("x&folder=/") == nil && Tool.cursor.link(login) == nil)
}

@Test func reposComeFromTheHomeFolderAndTheConversations() async throws {
    let home = try Home()
    try home.repo("Developer/shop-app")
    try home.repo(".tools/plugin")
    try home.repo(".hidden/dashboard")
    try home.git("worktree", "add", "-q", "-b", "fix-login", home.url.appending(path: "Developer/shop-app-login").path, in: "Developer/shop-app")
    try home.git("worktree", "add", "-q", "-b", "fix-cart", ".claude/worktrees/cart", in: "Developer/shop-app")
    // Someone's settings: the home folder is a repo too, and the others still show up.
    try home.git("init", "-q", "-b", "main", in: "")
    try home.write("Developer/shop-app/notes.txt", "two\n")
    let talk = { (tool: Tool, folder: String) in Conversation(tool: tool, key: folder, title: "", folder: home.url.appending(path: folder).path, started: nil, used: nil, bytes: 0, file: home.url) }
    let repos = Repos(home: home.url)
    let (found, refused) = await repos.all([talk(.claude, "Developer/shop-app/src"), talk(.claude, "Developer/shop-app"), talk(.cursor, ".hidden/dashboard"), talk(.codex, "gone")])
    let named = Dictionary(uniqueKeysWithValues: found.map { ($0.name, $0) })
    #expect(refused.isEmpty && Set(named.keys) == ["shop-app", "shop-app-login", "cart", "dashboard", home.url.lastPathComponent], "a tool's own download stays out")
    #expect(named["shop-app"]?.talks == [.claude: 2] && named["dashboard"]?.talks == [.cursor: 1])
    #expect(named["shop-app-login"]?.original == "shop-app" && named["shop-app-login"]?.branch == "fix-login" && named["shop-app"]?.original == nil)
    #expect(named["shop-app"]?.commit != nil && found.last?.commit == nil, "a repo without a commit comes last")
    #expect(await repos.pending(try #require(named["shop-app"])) == .known(changes: 2, toPush: nil), "Git sees its other copy too")
}

@Test func aFolderThatCannotBeReadIsNamed() async throws {
    let home = try Home()
    try home.repo("Documents/shop-app")
    let closed = home.url.appending(path: "Documents").path
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: closed)
    let (found, refused) = await Repos(home: home.url).all([])
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed)
    #expect(found.isEmpty && refused.map { ($0.path as NSString).lastPathComponent } == ["Documents"] && !refused[0].isProtected)
}

@Test func commitsToPushAreCounted() async throws {
    let home = try Home()
    try home.repo("origin")
    try home.git("clone", "-q", home.url.appending(path: "origin").path, home.url.appending(path: "copy").path, in: "")
    try home.git("commit", "-q", "--allow-empty", "-m", "More", in: "copy")
    #expect(await Repos(home: home.url).pending(Repo(folder: home.url.appending(path: "copy"))) == .known(changes: 0, toPush: 1))
}

@Test func whatOnlyARepoHolds() async throws {
    let home = try Home(), repos = Repos(home: home.url)
    func risks(_ path: String) async -> [Repos.Risk] {
        let found = await repos.all([]).found
        return await repos.risks(of: found.first { $0.name == path } ?? Repo(folder: home.url.appending(path: path)))
    }
    try home.repo("origin")
    #expect(await risks("origin") == [.commits], "no remote: its history is only here")
    try home.git("clone", "-q", home.url.appending(path: "origin").path, home.url.appending(path: "copy").path, in: "")
    #expect(await risks("copy") == [])
    try home.write("copy/notes.txt", "two\n")
    #expect(await risks("copy") == [.changes])
    try home.git("stash", "-q", in: "copy")
    #expect(await risks("copy") == [.commits], "set aside, and only here")
    try home.git("stash", "drop", "-q", in: "copy")
    try home.git("switch", "-q", "-c", "side", in: "copy")
    try home.git("commit", "-q", "--allow-empty", "-m", "More", in: "copy")
    try home.git("switch", "-q", "main", in: "copy")
    #expect(await repos.pending(Repo(folder: home.url.appending(path: "copy"))) == .known(changes: 0, toPush: 0))
    #expect(await risks("copy") == [.commits], "on another branch")
    try home.git("worktree", "add", "-q", home.url.appending(path: "copy-side").path, "side", in: "copy")
    #expect(await risks("copy") == [.commits, .copies(["copy-side"])])
    #expect(await risks("copy-side") == [], "its commits stay in the other one")
    #expect(await risks("not a repo") == [.unknown])
}

@Test func whatAnAIToolMadeInAHiddenFolder() async throws {
    let home = try Home(), scratch = ".gemini/antigravity/scratch", claude = "Library/Application Support/Claude/scratch-workspaces/a/b"
    try home.write("\(scratch)/photo-sorter/src/index.html", "x"); try home.write("\(scratch)/photo-sorter/node_modules/new.js", "x")
    let day = Date(timeIntervalSince1970: 1_766_000_000)
    try FileManager.default.setAttributes([.modificationDate: day], ofItemAtPath: home.url.appending(path: "\(scratch)/photo-sorter/src/index.html").path)
    try home.repo("\(scratch)/started-there")
    try home.repo("origin"); try home.git("clone", "-q", home.url.appending(path: "origin").path, home.url.appending(path: "\(scratch)/cloned").path, in: "")
    try home.write("\(claude)/scratch-1/budget.html", "x")
    try home.repo("\(claude)/scratch-2/inside")
    try home.git("worktree", "add", "-q", "-b", "fix", home.url.appending(path: "\(claude)/scratch-2/origin-fix").path, in: "origin")
    try FileManager.default.createDirectory(at: home.url.appending(path: "\(claude)/scratch-3"), withIntermediateDirectories: true)
    // The home folder can be a repo too: what is made in it is still a project of its own.
    try home.git("init", "-q", "-b", "main", in: "")
    let talk = Conversation(tool: .claude, key: "k", title: "Budget tracker", folder: home.url.appending(path: "\(claude)/scratch-1").path, started: nil, used: nil, bytes: 0, file: home.url)
    let repos = Repos(home: home.url), found = await repos.all([talk]).found, named = Dictionary(uniqueKeysWithValues: found.map { ($0.name, $0) })
    #expect(Set(named.keys) == ["photo-sorter", "started-there", "cloned", "Budget tracker", "inside", "origin", "origin-fix", home.url.lastPathComponent], "an empty folder is not a project")
    let photos = try #require(named["photo-sorter"]), budget = try #require(named["Budget tracker"])
    #expect(photos.maker == .antigravity && !photos.hasGit && photos.last == day, "what a tool downloads again says nothing")
    #expect(budget.maker == .claude && !budget.hasGit && budget.talks == [.claude: 1])
    #expect(named["started-there"]?.maker == .antigravity && named["started-there"]?.hasGit == true && named["inside"]?.maker == .claude)
    #expect(named["cloned"]?.maker == nil && named["origin-fix"]?.maker == nil, "a copy of something made elsewhere")
    #expect(await repos.risks(of: photos) == [.history])
    #expect(await repos.risks(of: budget) == [.history, .inUse])
}

@Test func whatSaysThatAnAIToolWasThere() async throws {
    let home = try Home()
    func commit(_ message: String, in path: String) throws { #expect(try home.git("commit", "-q", "--allow-empty", "-m", message, in: path) == 0) }
    try home.repo("signed")
    try commit("One\n\nCo-Authored-By: Claude Opus 5 <noreply@anthropic.com>", in: "signed")
    try commit("Two\n\nCo-authored-by: Codex <noreply@openai.com>\nCo-authored-by: Grok Build <cursoragent@cursor.com>", in: "signed")
    try home.git("commit", "-q", "--allow-empty", "--author", "Copilot <198982749+Copilot@users.noreply.github.com>", "-m", "Three", in: "signed")
    try home.repo("people")
    try commit("One\n\nCo-authored-by: Claude Martin <claude@example.com>\nCo-authored-by: Devin <devin@example.com>", in: "people")
    try commit("noreply@anthropic.com is not a signature here", in: "people")
    try home.repo("ready"); try home.write("ready/AGENTS.md", "x"); try home.write("ready/.cursor/rules/style.mdc", "x")
    try home.repo("talked")
    // The home folder can be a repo: there, .claude holds the settings of Claude Code.
    try home.git("init", "-q", "-b", "main", in: ""); try home.write(".claude/settings.json", "{}")
    let talk = Conversation(tool: .codex, key: "k", title: "", folder: home.url.appending(path: "talked").path, started: nil, used: nil, bytes: 0, file: home.url)
    let found = await Repos(home: home.url).all([talk]).found, named = Dictionary(uniqueKeysWithValues: found.map { ($0.name, $0) })
    let signed = try #require(named["signed"]), ready = try #require(named["ready"])
    #expect(signed.signed == .init(count: 3, all: 4, names: ["Claude Code", "Codex", "GitHub Copilot", "Grok Build"]) && signed.tools == [.claude, .codex, .cursor])
    #expect(signed.facts(size: 1, pending: nil, home: home.url).contains { $0 == ("AI commits", "3 of 4, with Claude Code, Codex, GitHub Copilot, and Grok Build") })
    #expect(named["people"]?.hasAI == false && named["people"]?.signed == nil, "a person can be called Claude")
    #expect(ready.hasAI && ready.signed == nil && ready.guides == ["AGENTS.md", ".cursor"] && ready.tools == [.cursor], "AGENTS.md is for all of them")
    #expect(named["talked"]?.hasAI == true && named["talked"]?.tools == [.codex])
    #expect(named[home.url.lastPathComponent]?.hasAI == false)
}

/// Asked for signatures, `git log` runs this program. The list of commits is read without it.
@Test func readingTheCommitsRunsNothing() async throws {
    let home = try Home(), trace = home.url.appending(path: "trace").path
    try home.repo("trap")
    let program = try home.write("program", "#!/bin/sh\ntouch '\(trace)'\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    // A commit that says it is signed.
    let tree = "tree 4b825dc642cb6eb9a060e54bf8d69288fbee4904\nauthor Ada <ada@example.com> 1766000000 +0000\ncommitter Ada <ada@example.com> 1766000000 +0000\ngpgsig -----BEGIN PGP SIGNATURE-----\n x\n -----END PGP SIGNATURE-----\n\nOne\n"
    let file = try home.write("commit", tree)
    try home.git("hash-object", "-w", "-t", "tree", "/dev/null", in: "trap")
    try home.git("config", "log.showSignature", "true", in: "trap"); try home.git("config", "gpg.program", program.path, in: "trap")
    let before = await Repos(home: home.url).all([]).found.first?.commit
    let id = try await Mole.output(["-C", home.url.appending(path: "trap").path, "hash-object", "-w", "-t", "commit", file.path], executable: Repos.git).trimmingCharacters(in: .newlines)
    try home.git("update-ref", "HEAD", id, in: "trap")
    let after = await Repos(home: home.url).all([]).found.first?.commit
    #expect(before != after && after == Date(timeIntervalSince1970: 1_766_000_000))
    #expect(!FileManager.default.fileExists(atPath: trace))
    // The trap works: Git itself falls into it.
    try home.git("log", in: "trap")
    #expect(FileManager.default.fileExists(atPath: trace))
}

/// Git runs what a repo's settings say, and a repo can come from anywhere.
@Test(arguments: ["filter.x.clean", "core.fsmonitor"]) func aTrappedRepoRunsNothing(setting: String) async throws {
    let home = try Home(), trace = home.url.appending(path: "trace").path
    try home.write("trap/.gitattributes", "*.txt filter=x\n")
    try home.repo("trap")
    try home.git("config", setting, "touch '\(trace)'; cat", in: "trap")
    try home.write("trap/notes.txt", "two\n")
    let repos = Repos(home: home.url), one = try #require(await repos.all([]).found.first)
    let pending = await repos.pending(one)
    #expect(pending == (setting == "filter.x.clean" ? .unknown : .known(changes: 1, toPush: nil)))
    #expect(!FileManager.default.fileExists(atPath: trace))
    // The trap works: Git itself falls into it.
    try home.git("status", in: "trap")
    #expect(FileManager.default.fileExists(atPath: trace))
}

@MainActor @Test func theRepoPageReadsTheConversationsFirst() async throws {
    let home = try Home()
    try home.repo("Developer/shop-app")
    try home.write("Developer/shop-app/node_modules/a.js", "x")
    try home.write(".claude/projects/-a/a.jsonl", #"{"type":"custom-title","customTitle":"One","cwd":"\#(home.url.path)/Developer/shop-app"}"#)
    let model = AIModel(home: home.url)
    model.open()
    // Read meanwhile by the Files page.
    model.open([Piece(path: home.url.path + "/Developer/shop-app", kind: .project, bytes: 40, changed: .now, hasGit: true), Piece(path: home.url.path + "/Developer/shop-app/node_modules", kind: .build, bytes: 60, changed: .now)])
    for _ in 0..<100 where model.date == nil { try await Task.sleep(for: .milliseconds(50)) }
    let repo = try #require(model.repos?.first)
    #expect(model.conversations?.count == 1 && repo.talks == [.claude: 1] && model.sizes[repo.id] == 100, "with its build files")
    #expect(model.leftovers?.map(\.kind) == [.project, .build] && model.leftovers?[0].bytes == 40, "each byte counts once on the page: \(model.leftovers ?? [])")
}

@MainActor @Test func theToolboxAddsTheProjects() async throws {
    let home = try Home()
    try home.write(".claude/skills/voice/SKILL.md", "---\ndescription: x\n---")
    try home.repo("Developer/shop-app")
    try home.write("Developer/shop-app/AGENTS.md", "x")
    try home.git("worktree", "add", "-q", "-b", "fix", home.url.appending(path: "Developer/shop-app-fix").path, in: "Developer/shop-app")
    try home.write("Developer/shop-app-fix/AGENTS.md", "x")
    let model = AIModel(home: home.url)
    model.open()
    for _ in 0..<100 where model.gear?.count != 2 { try await Task.sleep(for: .milliseconds(50)) }
    #expect(model.gear?.map(\.name).sorted() == ["AGENTS.md", "voice"], "a second working copy says nothing new")
    let putBack = model.keep(), skill = home.url.appending(path: ".claude/skills/voice"), away = home.url.appending(path: "away")
    try FileManager.default.moveItem(at: skill, to: away)
    model.forgetMissing()
    #expect(model.gear?.map(\.name) == ["AGENTS.md"])
    try FileManager.default.moveItem(at: away, to: skill)
    putBack()
    #expect(model.gear?.count == 2)
}

@Test func theDetailSaysOnlyWhatIsKnown() {
    let home = URL(fileURLWithPath: "/Users/ada")
    let talk = Conversation(tool: .cursor, key: "", title: "", folder: nil, started: nil, used: nil, bytes: 2_400_000, file: home)
    #expect(talk.subtitle(home: home) == "No project" && talk.facts(nil, home: home).map(\.value) == ["None", "Grok Build", "Unknown", "Unknown", "…", bytes(2_400_000)])
    #expect(!talk.facts(Exchange(), home: home).map(\.name).contains("Messages"), "a format that is not understood shows no number")
    #expect(Conversation.excerpt(String(repeating: "word ", count: 100)).count == 300)
    let repo = Repo(folder: home.appending(path: "Developer/shop-app"), original: "shop", branch: "main")
    #expect(repo.subtitle(home: home) == "main · Developer")
    #expect(repo.facts(size: nil, pending: .known(changes: 0, toPush: 1), home: home).map(\.value) == ["main", "None", "…", "shop", "Developer", "None", "1 commit"])
    #expect(repo.facts(size: 1, pending: .unknown, home: home).suffix(2).map(\.value) == ["Unknown", "Unknown"])
    let made = Repo(folder: home.appending(path: "Library/Application Support/Claude/scratch-workspaces/\(login)/\(login)/scratch-1"), maker: .claude, hasGit: false, title: "Budget tracker")
    #expect(made.name == "Budget tracker" && made.subtitle(home: home) == "Made by AI · no Git")
    #expect(made.facts(size: 1, pending: nil, home: home).map { "\($0.name): \($0.value)" } == ["Made by: Claude Code", "Last change: Unknown", "Size: \(bytes(1))", "Where: Library › Application Support › Claude › scratch-workspaces"])
    #expect(Repo(folder: home.appending(path: ".gemini/x"), branch: "main", maker: .antigravity).subtitle(home: home) == "Made by AI · main")
    #expect(!repo.holds(home) && !Repo(folder: home.appending(path: "x")).holds(home), "a folder of the home folder")
    #expect(Repo(folder: home).holds(home) && Repo(folder: URL(fileURLWithPath: "/Users")).holds(home) && !Repo(folder: URL(fileURLWithPath: "/Users/ad")).holds(home))
}
