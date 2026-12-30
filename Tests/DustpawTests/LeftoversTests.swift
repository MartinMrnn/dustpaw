import Foundation
import Testing
@testable import Dustpaw

/// A made-up home folder with a project, its site on the same disk, and the copies an AI tool made.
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
    func commit(_ folder: String, _ file: String, _ text: String) throws {
        try write("\(folder)/\(file)", text)
        try git("add", ".", in: folder)
        #expect(try git("commit", "-q", "-m", file, in: folder) == 0)
    }
    /// A project with its site, and one copy of it by Claude Code.
    func shop(copy: String = "login") throws -> Repo {
        try write("code/shop/.gitignore", "node_modules\n.env\nnotes/\n")
        try git("init", "-q", "-b", "main", in: "code/shop")
        try commit("code/shop", "index.js", "one\n")
        try git("init", "-q", "--bare", in: ".")
        try git("clone", "-q", "--bare", "code/shop", "shop.git", in: ".")
        try git("remote", "add", "origin", url.appending(path: "shop.git").path, in: "code/shop")
        try git("fetch", "-q", in: "code/shop")
        try git("worktree", "add", "-q", "-b", copy, ".claude/worktrees/\(copy)", in: "code/shop")
        return Repo(folder: url.appending(path: "code/shop/.claude/worktrees/\(copy)"), original: "shop")
    }
    var repos: Repos { Repos(home: url) }
}
private let later = Date.now + 3 * 86_400
private func leftover(_ repo: Repo, _ kind: Leftover.Kind = .copy) -> Leftover { Leftover(kind: kind, path: repo.folder.path, name: "shop", root: repo.folder.path, changed: .now) }
private func judge(_ home: Home, _ one: Leftover, used: InUse? = InUse([]), titles: [String: String] = [:], running: Set<String>? = [], talks: [Conversation] = [], now: Date = later) async -> Leftover {
    await Leftovers(home: home.url, used: used, titles: titles, running: running, talks: Talks(talks), now: now).judged(one)
}

@Test func aCopyGoesOnceItsWorkIsInTheMainBranch() async throws {
    let home = try Home(), copy = try home.shop(), at = "code/shop/.claude/worktrees/login"
    #expect(await judge(home, leftover(copy)).state == .unused, "nothing in it yet, for three days")
    #expect(await judge(home, leftover(copy), now: .now).state == .inUse, "it was just made")
    try home.write("\(at)/login.js", "a\n")
    #expect(await judge(home, leftover(copy)).state == .inUse, "not committed")
    try home.commit(at, "login.js", "a\n")
    #expect(await judge(home, leftover(copy)).state == .inUse, "only on its branch")
    try home.commit(at, "login.js", "b\n")
    // Two commits become one on the site, as GitHub does, then the file changes again there.
    try home.git("merge", "-q", "--squash", "login", in: "code/shop")
    try home.git("commit", "-q", "-m", "Login", in: "code/shop")
    #expect(await judge(home, leftover(copy)).state == .inUse, "the site does not have it")
    try home.commit("code/shop", "login.js", "c\n")
    try home.git("push", "-q", "origin", "main", in: "code/shop")
    #expect(await judge(home, leftover(copy)).state == .unused)
    #expect(await judge(home, leftover(copy), used: InUse([copy.folder.path + "/login.js"])).state == .inUse, "a program has one of its files open")
    #expect(await judge(home, leftover(copy), used: InUse([copy.folder.path + "-2"])).state == .unused, "another folder with almost the same name")
    #expect(await judge(home, leftover(copy), used: nil).state == .unknown, "macOS did not say")
}

/// Someone may go back to it: nothing suggests removing the folder it needs.
@Test func aCopyWaitsAMonthAfterItsLastConversation() async throws {
    let home = try Home(), copy = try home.shop(), path = copy.folder.path
    func after(_ days: Double?, in folder: String) async -> Leftover {
        await judge(home, leftover(copy), talks: [Conversation(tool: .codex, key: "1", title: "Login", folder: folder, started: nil, used: days.map { later - $0 * 86_400 }, bytes: 1, file: home.url)])
    }
    let recent = await after(29, in: path + "/src"), old = await after(31, in: path + "/src"), undated = await after(nil, in: path), beside = await after(1, in: path + "-2")
    #expect(recent.state == .inUse && recent.talks == [.codex: 1])
    #expect(old.state == .unused && old.talks == [.codex: 1])
    #expect(undated.state == .inUse, "nobody knows when")
    #expect(beside.state == .unused, "in another folder")
    let year = Date.now + 365 * 86_400, shop = leftover(Repo(folder: home.url.appending(path: "code/alone")), .project)
    try home.write("code/alone/a.txt", "x"); try home.git("init", "-q", "-b", "main", in: "code/alone"); try home.commit("code/alone", "a.txt", "y")
    try home.git("remote", "add", "origin", home.url.appending(path: "alone.git").path, in: "code/alone"); try home.git("clone", "-q", "--bare", "code/alone", "alone.git", in: "."); try home.git("fetch", "-q", in: "code/alone")
    let question = Conversation(tool: .claude, key: "2", title: "Why", folder: shop.path, started: nil, used: year - 86_400, bytes: 1, file: home.url)
    let finished = await judge(home, shop, now: year), asked = await judge(home, shop, talks: [question], now: year)
    #expect(finished.state == .unused && asked.state == .inUse, "a finished project too")
}

@Test func whatExistsOnlyHereStays() async throws {
    let home = try Home(), copy = try home.shop(), at = "code/shop/.claude/worktrees/login"
    try home.write("\(at)/.env", "KEY=1")
    try home.write("\(at)/notes/ideas.md", "x")
    try home.write("\(at)/package.json", "{}")
    try home.git("add", "package.json", in: at)
    try home.git("commit", "-q", "-m", "x", in: at)
    try home.git("push", "-q", "origin", "login:main", in: at)
    try home.write("\(at)/node_modules/left-pad/index.js", "x")
    var one = leftover(copy)
    one.bytes = 1_000_000
    one = await judge(home, one)
    #expect(one.state == .unused && one.stays == [".env", "notes"] && one.kept > 0 && one.goes == one.bytes - one.kept, "\(one)")
    #expect(Set(one.items.map(\.lastPathComponent)) == [".git", ".gitignore", "index.js", "node_modules", "package.json"])
    // One level down, only what is next to it leaves.
    one.stays = ["notes/ideas.md"]
    try home.write("\(at)/notes/old.md", "x")
    #expect(one.items.map(\.lastPathComponent).contains("old.md") && !one.items.map(\.lastPathComponent).contains("notes"))
}

@Test func aProjectIsFinishedWithAllItsBranches() async throws {
    let home = try Home()
    _ = try home.shop()
    let shop = leftover(Repo(folder: home.url.appending(path: "code/shop")), .project), year = Date.now + 365 * 86_400
    #expect(await judge(home, shop, now: year).state == .inUse, "its other copy needs it")
    try home.git("worktree", "remove", ".claude/worktrees/login", in: "code/shop")
    #expect(await judge(home, shop, now: year).state == .unused)
    #expect(await judge(home, shop, now: later).state == .inUse, "changed less than 6 months ago")
    try home.git("checkout", "-q", "-b", "idea", in: "code/shop")
    try home.commit("code/shop", "idea.txt", "x")
    try home.git("checkout", "-q", "main", in: "code/shop")
    #expect(await judge(home, shop, now: year).state == .inUse, "a branch nobody else has")
    try home.git("branch", "-q", "-D", "idea", in: "code/shop")
    try home.write("code/shop/index.js", "two\n")
    try home.git("stash", "-q", in: "code/shop")
    #expect(await judge(home, shop, now: year).state == .inUse, "something is stashed")
    // Without a site, this may be the only copy.
    try home.write("code/alone/a.txt", "x")
    try home.git("init", "-q", "-b", "main", in: "code/alone")
    try home.commit("code/alone", "a.txt", "y")
    #expect(await judge(home, leftover(Repo(folder: home.url.appending(path: "code/alone")), .project), now: year).state == .inUse)
    #expect(await judge(home, leftover(Repo(folder: home.url.appending(path: "code")), .project), now: year).state == .unknown, "no Git at all")
}

/// Git runs what the settings of a repo say.
@Test func judgingRunsNothing() async throws {
    let home = try Home(), copy = try home.shop(), trace = home.url.appending(path: "trace").path
    try home.commit("code/shop/.claude/worktrees/login", "a.txt", "a")
    for (name, value) in [("log.showSignature", "true"), ("gpg.program", "touch '\(trace)'"), ("diff.external", "touch '\(trace)'"), ("core.fsmonitor", "touch '\(trace)'"), ("core.pager", "touch '\(trace)'")] { try home.git("config", name, value, in: "code/shop") }
    _ = await judge(home, leftover(copy))
    #expect(!FileManager.default.fileExists(atPath: trace))
}

@Test func aTemporaryFolderGoesWithItsConversation() async throws {
    let home = try Home(), id = "11111111-2222-3333-4444-555555555555", path = home.url.appending(path: "tmp/\(id)").path
    try home.write("tmp/\(id)/a.txt", "x")
    var one = Leftover(kind: .temporary, path: path, name: "Login", root: path)
    #expect(await judge(home, one, titles: [id: "Login"]).state == .unused)
    #expect(await judge(home, one, titles: [id: "Login"], running: [id]).state == .inUse)
    #expect(await judge(home, one).state == .unused, "a deleted conversation is over")
    #expect(await judge(home, one, running: nil).state == .unknown, "Claude Code does not say")
    let other = try home.write("tmp/tasks/a.txt", "x").deletingLastPathComponent().path
    #expect(await judge(home, Leftover(kind: .temporary, path: other, name: "tasks", root: other)).state == .unknown, "not named after a conversation")
    try home.write("tmp/\(id)/try/a.txt", "x")
    try home.git("init", "-q", "-b", "main", in: "tmp/\(id)/try")
    try home.commit("tmp/\(id)/try", "a.txt", "y")
    one.repos = [path + "/try"]
    #expect(await judge(home, one, titles: [id: "Login"]).state == .inUse, "its commits exist nowhere else")
}

/// A line of Claude Code, with where this conversation keeps its drafts.
private func note(_ room: String) -> String { #"{"type":"attachment","attachment":{"type":"environment"},"rendered":[{"role":"user","content":" - Shell: zsh\n - Scratchpad directory: \#(room)/scratchpad, always use it"}]}"# + "\n" }
private let shopTalk = "11111111-2222-3333-4444-555555555555", otherTalk = "99999999-2222-3333-4444-555555555555"

@Test func aNumberedFolderBelongsToTheConversationThatNamesIt() async throws {
    let home = try Home(), room = home.url.appending(path: "tmp/claude-501/s/111111111111").path
    // The other one only talks about that folder, then says where its own is.
    let quote = #"{"type":"attachment","attachment":{"type":"file","name":"environment"},"rendered":[{"role":"user","content":"Scratchpad directory: \#(room)/scratchpad"}]}"# + "\n"
    try home.write(".claude/projects/-shop/\(shopTalk).jsonl", quote.replacing("111111111111", with: "333333333333") + note(room))
    try home.write(".claude/projects/-other/\(otherTalk).jsonl", quote + note("/private/tmp/claude-501/s/222222222222"))
    let rooms = Conversations(home: home.url).rooms()
    #expect(rooms == [plain(room): [shopTalk], "/tmp/claude-501/s/222222222222": [otherTalk]])

    try home.write("tmp/claude-501/s/111111111111/scratchpad/a.txt", "x")
    let one = Leftover(kind: .temporary, path: room, name: "", root: room)
    func judged(_ running: Set<String>?, _ rooms: [String: Set<String>]) async -> Leftover { await Leftovers(home: home.url, used: InUse([]), rooms: rooms, running: running, now: later).judged(one) }
    #expect(await judged([], rooms).state == .unused)
    #expect(await judged([], rooms).isOver)
    #expect(await judged([shopTalk], rooms).state == .inUse, "it goes on")
    #expect(await judged([shopTalk], rooms).isOver == false)
    #expect(await judged([], [:]).state == .unknown, "nothing says whose it is")
    #expect(await judged(nil, rooms).isOver == false, "Claude Code does not say")
    #expect(await judged([otherTalk], [plain(room): [shopTalk, otherTalk]]).state == .inUse, "a copy of the conversation goes on in it")
}

@Test func aNumberedFolderHasTheTitleOfItsConversation() async throws {
    let room = "/private/tmp/claude-501/s/111111111111", lost = "/private/tmp/claude-501/s/222222222222"
    let pieces = [room, lost].map { Piece(path: $0, kind: .temporary, bytes: 1000, changed: .now) }
    let all = await Leftovers(home: URL(fileURLWithPath: "/nowhere"), used: InUse([]), titles: [shopTalk: "Fix the login"], rooms: [plain(room): [shopTalk]], now: later).all([], pieces, Traces())
    #expect(all.map(\.name) == ["Fix the login", "222222222222"])
}

@Test func workInsideATemporaryFolderIsTheUsersCall() async throws {
    let home = try Home(), path = home.url.appending(path: "tmp/\(shopTalk)").path
    // The folder itself is a project.
    try home.write("tmp/\(shopTalk)/a.txt", "x"); try home.git("init", "-q", "-b", "main", in: "tmp/\(shopTalk)")
    let judge = Leftovers(home: home.url, used: InUse([]), now: later), one = await judge.fresh(.temporary, path)
    #expect(one.repos == [path] && one.isOver && one.state != .unused)
    #expect(one.isUnsaved(later) && !one.isOffered(later))
    #expect(!one.isUnsaved(.now), "it changed today")
    let piece = Piece(path: "/private/tmp/claude-501/shop/\(shopTalk)", kind: .temporary, bytes: 1, changed: .now, hasGit: true)
    #expect(await judge.all([], [piece], Traces()).first?.repos == [piece.path])
}

@Test func aScanOffersWhatWasLeftAlone() async throws {
    let day = 86_400.0, now = Date.now
    func one(_ kind: Leftover.Kind, changed: Double = 0, worked: Double = 0, state: Block.State = .unused) -> Leftover { Leftover(kind: kind, path: "/a", name: "a", root: "/a", changed: now - changed * day, worked: now - worked * day, state: state) }
    #expect(one(.temporary, changed: 1.1).isOffered(now) && !one(.temporary, changed: 0.9).isOffered(now))
    #expect(one(.build, changed: 0, worked: 7.1).isOffered(now) && !one(.build, changed: 30, worked: 6.9).isOffered(now), "what counts is the project")
    #expect(one(.copy).isOffered(now), "a copy has its own day")
    #expect(!one(.project, changed: 900).isOffered(now), "a project is not a leftover")
    for state in [Block.State.inUse, .unknown] { #expect(!one(.copy, state: state).isOffered(now)) }
}

@Test func aBuildFollowsItsProject() async throws {
    let home = try Home(), week = Date.now + 8 * 86_400
    _ = try home.shop(); try home.write("code/shop/package.json", "{}"); try home.write("code/shop/app/node_modules/a.js", "x"); try home.write("code/shop/app/package.json", "{}")
    let path = home.url.appending(path: "code/shop/app/node_modules").path, root = home.url.appending(path: "code/shop").path
    let one = await Leftovers(home: home.url, used: InUse([]), now: week).fresh(.build, path)
    #expect(one.root == root && one.isOffered(week) && !one.isOffered(.now))
    // A file right in the project.
    try FileManager.default.setAttributes([.modificationDate: week - 3600], ofItemAtPath: root + "/index.js")
    #expect(await Leftovers(home: home.url, used: InUse([]), now: week).fresh(.build, path).isOffered(week) == false)
    #expect(await Leftovers(home: home.url, used: InUse([root]), now: week + 30 * 86_400).fresh(.build, path).state == .inUse)
    let found = await Leftovers(home: home.url, used: InUse([]), now: week).all([Repo(folder: URL(fileURLWithPath: root))], [Piece(path: root, kind: .project, bytes: 1, changed: week - 60, hasGit: true), Piece(path: path, kind: .build, bytes: 1, changed: .distantPast)], Traces())
    #expect(found.first { $0.kind == .build }?.worked == week - 60)
}

@MainActor @Test func aScanNeverMakesMacOSAsk() async throws {
    let home = try Home(), _ = try home.shop(), id = shopTalk
    try home.write("places/claude-501/shop/\(id)/a.txt", "x"); try home.write(".claude/projects/-shop/\(id).jsonl", "{}\n"); try home.write(".claude/sessions/.keep", "")
    try home.write("code/shop/package.json", "{}"); try home.write("code/shop/node_modules/a.js", "x")
    let defaults = try #require(UserDefaults(suiteName: "dustpaw-\(UUID())")), files = FilesModel(home: home.url, places: [Place(folder: home.url.appending(path: "places"), kind: .temporary)], defaults: defaults)
    #expect(await files.pieces().map(\.kind) == [.temporary] && !files.isAllowed && files.scan == nil)
    let ai = AIModel(home: home.url, root: home.url), few = await ai.leftovers(in: files.pieces(), isWhole: false)
    #expect(ai.repos == nil && few.allSatisfy { $0.kind != .project && $0.kind != .copy })
    // Once a page may read the home folder.
    files.read(); let pieces = await files.pieces()
    #expect(files.scan != nil && pieces.contains { $0.kind == .build } && pieces.contains { $0.kind == .temporary })
    let all = await ai.leftovers(in: pieces, isWhole: true)
    #expect(Set(all.map(\.kind)).isSuperset(of: [.project, .copy, .build]) && !ai.isReading)
    // Clean moved it to the Trash: the page of AI and dev does not wait for its next reading.
    try FileManager.default.removeItem(at: home.url.appending(path: "code/shop/node_modules")); ai.open()
    #expect(ai.leftovers?.isEmpty == false && ai.leftovers?.contains { $0.kind == .build } == false)
}

@Test func buildFilesLeaveWithTheirProjectOrAlone() async throws {
    let home = try Home(), copy = try home.shop(), shop = Repo(folder: home.url.appending(path: "code/shop"), signed: .init(count: 1, all: 2, names: ["Claude Code"]))
    func build(_ path: String) -> Piece { Piece(path: home.url.appending(path: path).path, kind: .build, bytes: 1000, changed: .now) }
    let pieces = [Piece(path: copy.folder.path, kind: .project, bytes: 50, changed: .now, hasGit: true), build("code/shop/.claude/worktrees/login/node_modules"), build("code/shop/node_modules"), build("play/target"), build(".cargo/registry")]
    let all = await Leftovers(home: home.url, used: InUse([]), now: later).all([shop, copy], pieces, Traces())
    func one(_ path: String) -> Leftover? { all.first { $0.path == home.url.appending(path: path).path } }
    #expect(one("code/shop/.claude/worktrees/login")?.bytes == 1050 && one("code/shop/.claude/worktrees/login/node_modules") == nil, "it leaves with its build files")
    #expect(one("code/shop")?.state == .inUse && one("code/shop/node_modules")?.state == .unused && one("code/shop/node_modules")?.owner == .tool(.claude))
    #expect(one("play/target")?.name == "play" && one("play/target")?.owner == .unknown && one(".cargo/registry") == nil, "what an app hides is its own")
    let busy = await Leftovers(home: home.url, used: InUse([shop.folder.path]), now: later).all([shop, copy], pieces, Traces())
    #expect(busy.first { $0.path.hasSuffix("shop/node_modules") }?.state == .inUse, "someone works in the project")
}

// MARK: who put it there

@Test func anOwnerNeedsAProof() throws {
    let home = URL(fileURLWithPath: "/Users/ada"), none = Traces()
    func repo(_ path: String, original: String? = nil, signed: [String] = [], isYours: Bool = false) -> Repo {
        Repo(folder: home.appending(path: path), original: original, signed: signed.isEmpty ? nil : .init(count: 1, all: 2, names: signed), isYours: isYours)
    }
    #expect(Owner(repo("shop/.claude/worktrees/a", original: "shop"), none) == .tool(.claude) && Owner(repo(".codex/worktrees/1/shop", original: "shop"), none) == .tool(.codex))
    #expect(Owner(repo("shop", signed: ["GitHub Copilot", "Codex"], isYours: true), none) == .tool(.codex))
    #expect(Owner(repo("shop-fix", original: "shop", signed: ["Claude Code"]), none) == .unknown, "its commits are those of the project")
    #expect(Owner(repo("shop-fix", original: "shop"), Traces(folders: ["/Users/ada/shop-fix"])) == .tool(.claude))
    #expect(Owner(repo("notes", isYours: true), none) == .you && Owner(repo("notes"), none) == .unknown)
    #expect(Owner.tool(of: "/private/tmp/claude-501/shop/1") == .claude && Owner.tool(of: "/private/tmp/claudette/1") == nil && Owner.tool(of: "/Users/ada/claude/x") == nil)
    #expect(Owner.unknown.name == "No trace of an AI")
    // An installer that was asked for it, before it arrived.
    let day = Date(timeIntervalSince1970: 1_800_000_000), traces = Traces(tools: ["npm serve": [day], "npm old": [day + 86_400]])
    func npm(_ name: String) -> Program { Program(name: name, installer: .npm, file: home.appending(path: name), installed: day + 5) }
    #expect(Owner(npm("serve"), traces) == .tool(.claude) && Owner(npm("old"), traces) == .unknown && Owner(npm("other"), traces) == .unknown)
}

@Test(arguments: [
    ("brew install ripgrep jq", ["Homebrew jq", "Homebrew ripgrep"], []),
    ("cd /tmp && HOMEBREW_NO_AUTO_UPDATE=1 brew install --quiet oven-sh/bun/bun python@3.12 2>&1 | tail -5", ["Homebrew bun", "Homebrew python@3.12"], []),
    ("npm install -g @openai/codex@latest serve@14", ["npm @openai/codex", "npm serve"], []),
    ("npm install left-pad", [], []), ("brew list", [], []), ("echo brew install jq", [], []),
    ("uv tool install 'ruff>=0.5'; pipx install black==24.1; cargo install --version 1.2 bat; go install example.com/x/hey@latest", ["Go hey", "Rust bat", "pipx black", "uv ruff"], []),
    ("git clone --depth 1 https://github.com/ada/shop.git", [], ["/Users/ada/code/shop"]),
    ("git clone git@github.com:ada/shop.git ../other", [], ["/Users/ada/other"]),
    ("cd shop && git worktree add -b fix ../shop-fix main", [], ["/Users/ada/code/shop-fix"]),
    ("git -C /Users/ada/shop worktree add .claude/worktrees/a", [], ["/Users/ada/shop/.claude/worktrees/a"]),
    ("git clone $URL $DIR", [], []),
]) func aCommandSaysWhatItMade(command: String, tools: [String], folders: [String]) {
    var traces = Traces()
    traces.read(command, in: "/Users/ada/code", on: .now)
    #expect(traces.tools.keys.sorted() == tools.sorted() && traces.folders.sorted() == folders)
}

@Test func theCommandsComeFromTheConversations() throws {
    let home = try Home(), line = #"{"type":"assistant","message":{"content":[{"type":"text","text":"Then brew install fd"},{"type":"tool_use","name":"Bash","input":{"command":"brew install %"}}]},"timestamp":"2026-12-20T09:12:05.000Z","cwd":"/Users/ada"}"#
    try home.write(".claude/projects/-a/one.jsonl", line.replacing("%", with: "jq"))
    try home.write(".claude/projects/-a/one/subagents/agent-1.jsonl", line.replacing("%", with: "ripgrep"))
    let date = try Date("2026-12-20T09:12:05Z", strategy: .iso8601)
    #expect(Conversations(home: home.url).traces() == Traces(tools: ["Homebrew jq": [date], "Homebrew ripgrep": [date]]), "what is said is not what was run")
}

@Test func macOSSaysWhereProgramsWork() throws {
    let home = try Home(), process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sleep"); process.arguments = ["20"]; process.currentDirectoryURL = home.url
    try process.run()
    defer { process.terminate() }
    let used = try #require(InUse.read())
    #expect(used.holds(home.url.path) && !used.holds(home.url.path + "x"))
}
