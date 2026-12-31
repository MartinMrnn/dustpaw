import Foundation
import Testing
@testable import Dustpaw

/// A made-up home folder, a made-up Mole and a made-up Trash: nothing real is touched.
private final class Desk: Sendable {
    let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "dustpaw-\(UUID())")
    var home: String { url.appending(path: "home").path }
    var mo: String { url.appending(path: "mo").path }
    var list: String { url.appending(path: "clean-list.txt").path }

    init() throws { for folder in ["home", "bin"] { try FileManager.default.createDirectory(at: url.appending(path: folder), withIntermediateDirectories: true) } }
    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult func folder(_ path: String) throws -> String {
        try FileManager.default.createDirectory(atPath: "\(home)/\(path)", withIntermediateDirectories: true)
        return "\(home)/\(path)"
    }
    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: "\(home)/\(path)") }
    /// What happened, in order: Mole and the Trash both write here.
    var order: [String] { ((try? String(contentsOf: url.appending(path: "order"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }

    /// None is open until a test says so.
    let apps = MadeUpApps()
    /// "locked" folders are refused, like those macOS keeps to itself.
    func yourCall() -> YourCall {
        let url = url
        return YourCall(home: home, tmp: url.appending(path: "tmp").path, used: { InUse([]) }, now: { .now + 8 * 86_400 }, openApps: apps.seen()) { item in
            if item.path.contains("locked") { throw CocoaError(.fileWriteNoPermission) }
            let there = url.appending(path: "bin/\(UUID())"), log = url.appending(path: "order")
            try FileManager.default.moveItem(at: item, to: there)
            try (((try? String(contentsOf: log, encoding: .utf8)) ?? "") + "trash \(item.lastPathComponent)\n").write(to: log, atomically: true, encoding: .utf8)
            return there
        }
    }

    func git(_ arguments: String..., in folder: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: try #require(Repos.git))
        process.arguments = ["-C", "\(home)/\(folder)", "-c", "user.name=Ada", "-c", "user.email=ada@example.com", "-c", "commit.gpgsign=false"] + arguments
        process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        try process.run(); process.waitUntilExit()
        #expect(process.terminationStatus == 0, "git \(arguments)")
    }
    /// A project with a working copy for each name.
    func project(_ name: String, copies: [String]) throws {
        try folder("dev/\(name)")
        try Data("one\n".utf8).write(to: URL(fileURLWithPath: "\(home)/dev/\(name)/notes.txt"))
        try git("init", "-q", "-b", "main", in: "dev/\(name)"); try git("add", ".", in: "dev/\(name)"); try git("commit", "-q", "-m", "Start", in: "dev/\(name)")
        for copy in copies { try git("worktree", "add", "-q", "-b", copy, "\(home)/dev/\(name)/.claude/worktrees/\(copy)", in: "dev/\(name)") }
    }
    func change(_ path: String) throws { try Data("two\n".utf8).write(to: URL(fileURLWithPath: "\(home)/\(path)/notes.txt")) }

    /// Finds `lines` when it scans. Cleaning deletes the only cache, then does `end`.
    func mole(_ lines: String = "", end: String = "echo =====; echo 'Removed: 1.42GB'; echo =====") throws {
        let cache = "/Users/me/Library/Caches/Google/Chrome/Default", log = url.appending(path: "operations.log").path
        try """
        #!/bin/bash
        case "$1 $2" in
        "history "*) echo '{"sessions":[],"logs":{"operations":"\(log)"}}';;
        "purge --dry-run") echo "✓ [DRY RUN] \(home)/dev/notes/target, 2.1MB";;
        "clean --dry-run") printf '=== Browsers ===\\n\(cache)  # 1.42GB\\n' > "\(list)"
          echo "➤ Browsers"; echo "  ○ Chrome cache · 1.42GB dry"; echo "➤ Large files"; printf '%s\\n' "\(lines)"
          echo =====; echo "Potential space: 1.42GB"; echo "Detailed file list: \(list)"; echo =====;;
        "clean "*) echo mole >> "\(url.path)/order"
          echo "[$(date '+%Y-%m-%d %H:%M:%S')] [clean run=t] REMOVED \(cache) (1.42GB)" > "\(log)"
          echo "➤ Browsers"; echo "  ✓ Chrome cache · 1.42GB"; \(end);;
        *) exit 9;;
        esac
        """.write(toFile: mo, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mo)
    }
    /// Scanned, on the Clean page.
    @MainActor func model(_ lines: String, end: String? = nil, found: [Leftover] = []) async throws -> Model {
        if let end { try mole(lines, end: end) } else { try mole(lines) }
        let model = Model(file: url.appending(path: "reports.json"), mole: mo, yourCall: yourCall(), leftovers: { found })
        model.go(.clean); model.preview(.clean)
        try await wait { !model.isRunning }
        return model
    }
}

@MainActor private func wait(_ isDone: () -> Bool) async throws {
    for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
    try #require(isDone(), "took more than 10 seconds")
}
private func steps(_ lines: String) -> [Run.Step] {
    var run = Run(action: .clean, isPreview: true)
    for line in ("➤ Large files\n" + lines).split(separator: "\n") { run.ingest(String(line)) }
    return run.steps
}
private let docker = "Library/Containers/com.docker.docker/Data"

// MARK: what may leave

@Test(arguments: [
    ("Docker data", docker), ("OrbStack data", "Library/Group Containers/HUAQ24HBR6.dev.orbstack/data"), ("Xcode archives", "Library/Developer/Xcode/Archives"),
    ("Xcode builds", "Library/Developer/Xcode/DerivedData"), ("iPhone simulators", "Library/Developer/CoreSimulator/Devices"), ("iPhone backups", "Library/Application Support/MobileSync/Backup"),
    ("LM Studio models", ".lmstudio/models"), ("pnpm packages", "Library/pnpm/store/v10"), ("pnpm packages", ".local/share/pnpm/store"), ("Build files", "dev/notes/target"),
]) func eachThingLeavesFromItsOwnFolder(card: String, path: String) throws {
    let desk = try Desk(), call = desk.yourCall(), there = try desk.folder(path), other = try desk.folder("Documents")
    #expect(call.canGo(card, there))
    #expect(!call.canGo("Mail", there) && !call.canGo("Codex runtimes", there) && !call.canGo("Something new", there), "a name we do not know")
    #expect(!call.canGo(card, other) && !call.canGo(card, desk.home), "not where it should be")
    #expect(!call.canGo(card, there + "/../" + URL(fileURLWithPath: there).lastPathComponent) && !call.canGo(card, there + "/"))
}

@Test func aFolderBehindALinkStays() throws {
    let desk = try Desk(), call = desk.yourCall()
    try desk.folder("Library/Containers/com.docker.docker"); let elsewhere = try desk.folder("Documents")
    try FileManager.default.createSymbolicLink(atPath: "\(desk.home)/\(docker)", withDestinationPath: elsewhere)
    #expect(!call.canGo("Docker data", "\(desk.home)/\(docker)"))
    try desk.folder("real/target")
    try FileManager.default.createSymbolicLink(atPath: "\(desk.home)/dev", withDestinationPath: "\(desk.home)/real")
    #expect(!call.canGo("Build files", "\(desk.home)/dev/target") && call.canGo("Build files", "\(desk.home)/real/target"))
}

@Test func whatTheUserMayNotMoveStays() throws {
    let desk = try Desk(), call = desk.yourCall(), there = try desk.folder(".lmstudio/models"), above = "\(desk.home)/.lmstudio"
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: above)
    #expect(!call.canGo("LM Studio models", there))
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: above)
    #expect(call.canGo("LM Studio models", there))
    #expect(!call.canGo("Build files", try desk.folder("Library/Caches/thing")) && !call.canGo("macOS installer", "/Applications/Safari.app") && !call.canGo("macOS installer", "/Applications/Install macOS Tahoe.app"))
}

@Test func onlyKnownThingsGetACheckbox() async throws {
    let desk = try Desk(), there = try desk.folder(docker), mail = try desk.folder("Library/Mail")
    let rows = await desk.yourCall().cards(steps("  ⊙ Docker Desktop data · 8.61GB · \(there)\n  ⊙ Mail data · 2GB · \(mail)\n  ⊙ Something new · 1GB · \(there)\n"))
    // Docker is running: Mole gives its own figures, and no folder.
    #expect(await desk.yourCall().cards(steps("  ⊙ Docker storage · Images 3GB, 1GB reclaimable\n")).first?.canGo == false)
    #expect(rows.filter(\.canGo).map(\.name) == ["Docker data"])
    #expect(rows.first { $0.name == "Mail" }?.canGo == false && rows.first { $0.name == "Something new" }?.canGo == false)
    #expect(rows.first { $0.name == "Mail" }?.files?.first?.parts == [mail], "still there to look at")
}

@Test func buildFilesComeFromMolesOwnList() async throws {
    let desk = try Desk(), line = "  ⊙ Build artifacts · 2 dirs, 1.56GB · mo purge\n"
    let web = try desk.folder("dev/web/node_modules"), notes = try desk.folder("dev/notes/target")
    let rows = await desk.yourCall().cards(steps(line), purge: "○ DRY RUN MODE\n✓ [DRY RUN] \(web), 1.2GB\n✓ [DRY RUN] \(notes), 2.1MB\n✓ [DRY RUN] \(desk.home)/gone/target, 5GB\n")
    #expect(rows.first?.files?.map(\.name) == ["web / node_modules", "notes / target"] && rows.first?.bytes == 1.2021e9)
    #expect(rows.first?.picks.count == 2)
    let none = await desk.yourCall().cards(steps(line), purge: "No items selected\n")
    #expect(none.first?.canGo == false && none.first?.text == "Used in the last 7 days.")
    let failed = await desk.yourCall().cards(steps(line))
    #expect(failed.first?.canGo == false && failed.first?.text != "Used in the last 7 days.", "Mole did not answer")
}

@Test func eachWorkingCopyIsAFile() async throws {
    let desk = try Desk()
    try desk.project("web", copies: ["fix-login", "new-search"])
    // The Codex app keeps them one level lower, under the name of the project.
    try desk.git("worktree", "add", "-q", "-b", "codex", "\(desk.home)/.codex/worktrees/a1b2/web", in: "dev/web")
    try desk.folder("dev/web/.claude/worktrees/not-a-copy")
    let built = try desk.folder("dev/web/.claude/worktrees/fix-login/node_modules")
    let lines = "  ⊙ AI agent worktrees · 2GB · web · \(desk.home)/dev/web/.claude/worktrees\n  ⊙ AI agent worktrees · 1GB · Codex · \(desk.home)/.codex/worktrees\n  ⊙ Build artifacts · 1 dirs, 1GB · mo purge\n"
    let rows = await desk.yourCall().cards(steps(lines), purge: "✓ [DRY RUN] \(built), 1GB\n")
    let row = try #require(rows.first { $0.name == YourCall.worktrees })
    #expect(Set(row.files?.map(\.name) ?? []) == ["web / fix-login", "web / new-search", "web / a1b2"] && row.picks.count == 3)
    #expect(rows.first { $0.name == YourCall.builds }?.canGo == false, "it leaves with its working copy")
}

// MARK: the question

@Test func aWorkingCopySaysWhatWouldBeLost() async throws {
    let desk = try Desk(), call = desk.yourCall()
    try desk.project("web", copies: ["fix-login", "new-search"])
    let row = try #require(await call.cards(steps("  ⊙ AI agent worktrees · 2GB · web · \(desk.home)/dev/web/.claude/worktrees\n")).first)
    let login = Report.Pick(card: row.name, file: "web / fix-login"), search = Report.Pick(card: row.name, file: "web / new-search")
    #expect(await call.question(row, [login]).text == "All its changes are saved in the project.")
    try desk.change("dev/web/.claude/worktrees/fix-login")
    let one = await call.question(row, [login])
    #expect(one.name == "web / fix-login" && one.text == "Some changes are not committed: they exist only in this folder." && one.told == [login: [.changes]])
    #expect(await call.question(row, [login, search]).text == "web / fix-login: Some changes are not committed: they exist only in this folder.")
    // Committed, but on no branch: Git forgets it once the copy is gone.
    try desk.git("switch", "-q", "--detach", in: "dev/web/.claude/worktrees/new-search")
    try desk.git("commit", "-q", "--allow-empty", "-m", "More", in: "dev/web/.claude/worktrees/new-search")
    #expect(await call.question(row, [search]).text == "Some commits are on no branch: they are lost without this copy.")
}

/// The question of a working copy, then the last word before a clean.
@Test func whatBecomesOfItsConversationsIsSaid() async throws {
    let desk = try Desk(), call = desk.yourCall(), copy = "\(desk.home)/dev/web/.claude/worktrees/fix-login"
    try desk.project("web", copies: ["fix-login", "search"]); try desk.folder(".claude/projects/-web")
    for (id, folder) in [("1", copy), ("2", copy + "/src"), ("3", "\(desk.home)/dev/web")] { try Data("{\"type\":\"user\",\"cwd\":\"\(folder)\",\"timestamp\":\"2026-01-02T10:00:00Z\"}\n".utf8).write(to: URL(fileURLWithPath: "\(desk.home)/.claude/projects/-web/\(id).jsonl")) }
    let row = try #require(await call.cards(steps("  ⊙ AI agent worktrees · 2GB · web · \(desk.home)/dev/web/.claude/worktrees\n")).first)
    let said = "2 Claude Code conversations took place in it. Without this folder, you may not be able to continue them."
    let login = await call.question(row, [.init(card: row.name, file: "web / fix-login")]), search = await call.question(row, [.init(card: row.name, file: "web / search")])
    #expect(login.text == "All its changes are saved in the project.\n" + said)
    #expect(search.text == "All its changes are saved in the project.", "none took place there")
    var one = desk.copy("fix-login"); one.talks = [.claude: 2]
    let report = Report(Run(action: .clean, isPreview: true), leftovers: await call.sort([one, desk.copy("search")], []).leftovers), picks = Set(report.own.flatMap(\.picks))
    #expect(report.talks(picks.filter { $0.file == "web / fix-login" }) == [said] && report.talks(picks.filter { $0.file == "web / search" }).isEmpty)
    let again = try JSONDecoder().decode(Report.self, from: JSONEncoder().encode(report))
    #expect(again.talks(picks) == Removal.talks([.claude: 2], .copy, isOne: false), "still there after a restart")
}

@MainActor @Test func tickingAsksFirst() async throws {
    let desk = try Desk(), there = try desk.folder(docker), model = try await desk.model("  ⊙ Docker Desktop data · 8.61GB · \(there)")
    let report = try #require(model.report), pick = Report.Pick(card: "Docker data", file: "Docker data"), cache = model.selection
    #expect(!cache.contains(pick) && cache.count == 1, "never ticked on its own")
    model.toggle([pick])
    try await wait { model.question != nil }
    #expect(!model.selection.contains(pick) && model.asking.isEmpty)
    #expect(model.question?.name == "Docker data" && model.question?.text == "Images, containers and volumes. May hold your databases." && model.question?.bytes == 8.61e9)
    model.include(try #require(model.question)); model.question = nil
    #expect(model.selection == cache.union([pick]) && model.mood.detail == "1.42\u{00A0}GB to delete, 8.61\u{00A0}GB to the Trash.")
    #expect(report.amount(of: model.selection) == "10.03\u{00A0}GB", "everything ticked, wherever it goes")
    #expect(report.call(model.selection) == "Clean 10.03\u{00A0}GB…", "the Trash frees nothing until it is emptied")
    #expect(report.call(cache) == "Free 1.42\u{00A0}GB…" && report.call([pick]) == "Move 8.61\u{00A0}GB to Trash…" && report.call([]) == "Nothing checked")
    model.toggle([pick])
    #expect(model.question == nil && model.selection == cache, "unticking asks nothing")
}

@MainActor @Test func theQuestionComesOnceTheAppIsClosed() async throws {
    let desk = try Desk(), there = try desk.folder(docker), model = try await desk.model("  ⊙ Docker Desktop data · 8.61GB · \(there)")
    let pick = Report.Pick(card: "Docker data", file: "Docker data"), cache = model.selection
    desk.apps.open("com.docker.docker")
    model.toggle([pick])
    try await wait { model.closing != nil }
    let closing = try #require(model.closing)
    #expect(closing.title == "Docker is open" && model.question == nil && model.asking == [pick])
    closing.quit(); model.toggle([pick])
    #expect(desk.apps.asked == ["com.docker.docker"] && model.closing === closing, "a second click changes nothing")
    desk.apps.close("com.docker.docker")
    try await wait { model.question != nil }
    #expect(model.question?.name == "Docker data" && model.closing == nil && model.asking.isEmpty)
    #expect(model.selection == cache && desk.exists(docker), "nothing without the user's answer")
    model.include(try #require(model.question))
    #expect(model.selection == cache.union([pick]))
}

@MainActor @Test(arguments: ["cancel", "page", "older report", "done", "scan"]) func noQuestionComesOutOfNowhere(how: String) async throws {
    let desk = try Desk(), there = try desk.folder(docker), model = try await desk.model("  ⊙ Docker Desktop data · 8.61GB · \(there)")
    let report = try #require(model.report), pick = Report.Pick(card: "Docker data", file: "Docker data")
    desk.apps.open("com.docker.docker")
    model.toggle([pick])
    try await wait { model.closing != nil }
    switch how {
    case "cancel": model.callOff()
    case "page": model.go(.overview)
    case "older report": model.go(.clean, old: report)
    case "done": model.close()
    default: model.preview(.clean)
    }
    #expect(model.closing == nil && model.asking.isEmpty)
    try await wait { desk.apps.watchers == 0 }
    desk.apps.close("com.docker.docker")
    try await wait { !model.isRunning }
    model.go(.clean)
    #expect(model.question == nil && model.closing == nil && !model.selection.contains(pick))
    // Nothing is left of it: the next click asks at once.
    model.toggle([pick])
    try await wait { model.question != nil }
    #expect(model.closing == nil)
}

@MainActor @Test func anotherCardEndsTheWait() async throws {
    let desk = try Desk(), there = try desk.folder(docker), backup = try desk.folder("Library/Application Support/MobileSync/Backup")
    let model = try await desk.model("  ⊙ Docker Desktop data · 8.61GB · \(there)\n  ⊙ iOS backups · 4GB · \(backup)")
    let phone = try #require(model.report?.block(.yours)?.rows.first { $0.name == "iPhone backups" }?.picks)
    desk.apps.open("com.docker.docker")
    model.toggle([.init(card: "Docker data", file: "Docker data")])
    try await wait { model.closing != nil }
    model.toggle(phone)
    try await wait { model.question != nil }
    #expect(model.question?.card == "iPhone backups" && model.closing == nil && model.asking.isEmpty)
    try await wait { desk.apps.watchers == 0 }
}

/// Clean leads to the large files: what was ticked waits.
@MainActor @Test func theWayBackFromFilesKeepsTheTicks() async throws {
    let desk = try Desk(); try desk.folder("dev/notes/target")
    let model = try await desk.model("  ⊙ Build artifacts · 1 dirs, 2.1MB · mo purge"), report = try #require(model.report)
    model.toggle(try #require(report.block(.leftovers)?.rows.first?.picks))
    let ticked = model.selection
    model.visit(.files); #expect(model.page == .files && model.report == nil)
    model.goBack(nil)
    #expect(model.page == .clean && model.report?.id == report.id)
    #expect(ticked.count == 2 && model.selection == ticked)
}

// MARK: the move

private extension Desk {
    /// A temporary folder of Claude Code, with its conversation.
    func room(_ number: String, talk: String, repo: Bool = false) throws -> Leftover {
        let path = url.appending(path: "tmp/claude-501/s/\(number)").path
        try FileManager.default.createDirectory(atPath: path + "/scratchpad/try", withIntermediateDirectories: true)
        try Data("draft".utf8).write(to: URL(fileURLWithPath: path + "/scratchpad/try/a.txt"))
        for folder in [".claude/sessions", ".claude/projects/-shop"] { try self.folder(folder) }
        try Data((#"{"type":"attachment","attachment":{"type":"environment"},"rendered":[{"content":"Scratchpad directory: \#(path)/scratchpad"}]}"# + "\n").utf8).write(to: URL(fileURLWithPath: "\(home)/.claude/projects/-shop/\(talk).jsonl"))
        if repo { try git("init", "-q", "-b", "main", in: "../tmp/claude-501/s/\(number)/scratchpad/try") }
        return Leftover(kind: .temporary, path: path, name: "Fix the login", root: path, bytes: 5000, repos: repo ? [path + "/scratchpad/try"] : [], state: repo ? .inUse : .unused, isOver: true)
    }
    /// The conversation goes on, in this very process.
    func goOn(_ talk: String) throws { try Data(#"{"pid":\#(getpid()),"sessionId":"\#(talk)"}"#.utf8).write(to: URL(fileURLWithPath: "\(home)/.claude/sessions/1.json")) }
    func copy(_ name: String) -> Leftover { Leftover(kind: .copy, path: "\(home)/dev/web/.claude/worktrees/\(name)", name: "web", root: "", bytes: 700, state: .unused) }

    @MainActor func include(_ model: Model, _ card: String) async throws {
        let row = try #require(model.report?.block(.yours)?.rows.first { $0.name == card })
        model.toggle(row.picks)
        try await wait { model.question != nil }
        model.include(model.question!); model.question = nil
    }
}

@MainActor @Test func moleGoesFirst() async throws {
    let desk = try Desk(), there = try desk.folder(docker); try desk.folder("dev/notes/target")
    let model = try await desk.model("  ⊙ Docker Desktop data · 8.61GB · \(there)\n  ⊙ Build artifacts · 1 dirs, 2.1MB · mo purge\n  ⊙ Codex runtimes · 1GB · ~/.cache/codex-runtimes")
    #expect(model.report?.block(.yours)?.rows.filter(\.canGo).map(\.name) == ["Docker data"] && model.report?.block(.leftovers)?.rows.map(\.name) == ["Build files"])
    try await desk.include(model, "Docker data"); model.apply()
    try await wait { !model.isRunning }
    let r = try #require(model.report)
    #expect(desk.order == ["mole", "trash Data"] && !desk.exists(docker) && desk.exists("dev/notes/target"))
    #expect(r.blocks.map(\.kind) == [.removed, .binned, .kept] && r.block(.binned)?.rows.map(\.name) == ["Docker data"])
    #expect(Set(r.block(.kept)?.rows.map(\.name) ?? []) == ["Build files", "Codex runtimes"])
    #expect(model.mood.title == "1.42GB freed." || model.mood.title == "1.42\u{00A0}GB freed.")
    #expect(model.mood.detail == "8.61\u{00A0}GB more once you empty the Trash.")
}

@MainActor @Test func theTrashAloneNeedsNoMole() async throws {
    let desk = try Desk(); try desk.folder("dev/notes/target")
    let model = try await desk.model("  ⊙ Build artifacts · 1 dirs, 2.1MB · mo purge")
    let picks = try #require(model.report?.block(.leftovers)?.rows.first?.picks)
    #expect(model.selection.isDisjoint(with: picks), "never ticked on its own")
    model.toggle(picks)
    #expect(model.question == nil && model.asking.isEmpty && model.selection.isSuperset(of: picks), "the card already says why")
    let all = model.selection; model.selection = all.filter { $0.card == "Build files" }
    #expect(model.mood.detail == "2.1\u{00A0}MB to the Trash.")
    // Ticked after the last word, while the page fades out: it stays.
    var hidden: [() -> Void] = []; model.turn = { hidden.append($0) }
    model.apply(); model.selection = all; #expect(hidden.count == 1 && !model.isRunning)
    model.turn = { $0() }; hidden.forEach { $0() }
    try await wait { !model.isRunning }
    let r = try #require(model.report)
    #expect(desk.order == ["trash target"] && r.isWithoutMole && r.blocks.map(\.kind) == [.binned, .kept] && r.total == nil)
    #expect(model.mood.title == "2.1\u{00A0}MB in the Trash." && model.mood.detail == "Empty it to free that space.")
    #expect(model.sessions.count == 1 && model.report(for: model.sessions[0])?.id == r.id, "in the history, though Mole knows nothing of it")
}

@MainActor @Test func aRefusalStaysWholeAndTheOthersGo() async throws {
    let desk = try Desk(); try desk.folder("dev/notes/target"); let locked = try desk.folder("dev/locked/node_modules")
    try desk.mole(); let call = desk.yourCall()
    let rows = await call.cards(steps("  ⊙ Build artifacts · 2 dirs, 1GB · mo purge\n"), purge: "✓ [DRY RUN] \(locked), 1GB\n✓ [DRY RUN] \(desk.home)/dev/notes/target, 2.1MB\n")
    let (moved, refused) = await call.move(rows, told: [:])
    #expect(moved.first?.files?.map(\.name) == ["notes / target"] && refused.first?.files?.map(\.name) == ["locked / node_modules"])
    #expect(refused.first?.text == CocoaError(.fileWriteNoPermission).localizedDescription && desk.exists("dev/locked/node_modules") && !desk.exists("dev/notes/target"))
}

// MARK: what the tools left behind

private let talk = "11111111-2222-3333-4444-555555555555", other = "99999999-2222-3333-4444-555555555555"

@Test func provenThingsHaveAPartOfTheirOwn() async throws {
    let desk = try Desk(), call = desk.yourCall()
    try desk.project("web", copies: ["fix-login", "search"]); try desk.folder("dev/notes/target"); try desk.folder("dev/shop/node_modules")
    let rows = await call.cards(steps("  ⊙ AI agent worktrees · 2GB · web · \(desk.home)/dev/web/.claude/worktrees\n  ⊙ Build artifacts · 1 dirs, 2.1MB · mo purge\n"), purge: "✓ [DRY RUN] \(desk.home)/dev/notes/target, 2.1MB\n✓ [DRY RUN] \(desk.home)/dev/shop/node_modules, 9MB\n")
    let room = try desk.room("111111111111", talk: talk), twin = try desk.room("222222222222", talk: other)
    // Someone worked in the shop this week: Dustpaw knows better than Mole.
    let shop = Leftover(kind: .build, path: "\(desk.home)/dev/shop/node_modules", name: "shop", root: "", bytes: 9, worked: .now + 7 * 86_400, state: .unused)
    let (leftovers, yours) = await call.sort([desk.copy("fix-login"), room, twin, shop], rows)
    #expect(leftovers.map(\.name) == ["Build files", "Temporary folders", "Finished copies"])
    #expect(leftovers[0].files?.map(\.name) == ["notes / target"] && leftovers[2].files?.map(\.name) == ["web / fix-login"] && leftovers[2].bytes == 700)
    #expect(Set(leftovers[1].picks).count == 2, "two conversations with one title: a box each")
    #expect(leftovers.allSatisfy { !$0.text.isEmpty && $0.canGo })
    #expect(yours.map(\.name) == ["AI agent worktrees"] && yours[0].files?.map(\.name) == ["web / search"] && !yours[0].text.isEmpty, "never in both")
    #expect(await call.sort([], []).leftovers.isEmpty)
}

@Test func everyCardSaysWhyAndWhatItChanges() throws {
    // All that `canGo` lets through, and all the ways Mole's own finds are sorted.
    let own = ["Docker data", "OrbStack data", "Xcode archives", "Xcode builds", "iPhone simulators", "iPhone backups", "LM Studio models", "pnpm packages", "macOS installer", "AI agent worktrees", "Unsaved drafts"]
    for card in own { #expect(Report.Row(name: card, text: "", files: [.init(name: card, bytes: 1, parts: [], canGo: true)]).about(.yours) != nil, "\(card)") }
    for card in ["Temporary folders", "Finished copies", "Build files"] { #expect(Report.Row(name: card, text: "", files: [.init(name: card, bytes: 1, parts: [], canGo: true)]).about(.leftovers) != nil, "\(card)") }
    let list = """
    === Everything ===
    /Users/me/Library/Caches/Google/Chrome/Default  # 1GB
    /Users/me/Library/Caches/com.example.notes  # 1GB
    /Users/me/Library/Caches/com.apple.helpd  # 1GB
    /Users/me/Library/Logs/Example/a.log  # 1GB
    /Users/me/.npm/_cacache  # 1GB
    /Users/me/.Trash/old  # 1GB
    /Users/me/.lesshst  # 1GB
    /opt/example  # 1GB
    === App leftovers ===
    /Users/me/Library/Application Support/Gone  # 1GB
    """
    let report = Report(Run(action: .clean, isPreview: true), items: Item.preview(list)), rows = report.choices.flatMap(\.rows)
    #expect(rows.count == 9)
    for block in report.choices { for row in block.rows { #expect(row.about(block.kind) != nil, "\(row.name)") } }
    #expect(Report.Row(name: "Build files", text: "Used in the last 7 days.", files: []).about(.yours) == nil && rows[0].about(.removed) == nil)
}

@MainActor @Test func eachLineKnowsWhereItIs() async throws {
    let desk = try Desk(), room = try desk.room("111111111111", talk: talk), there = try desk.folder(docker)
    let report = try #require(try await desk.model("  ⊙ Docker Desktop data · 8.61GB · \(there)", found: [room]).report)
    try Data("=== Browsers ===\n/a/Google/Chrome/Small  # 1MB\n/a/Google/Chrome/Big  # 1GB\n/a/Slack/Caches/x  # 1GB\n".utf8).write(to: URL(fileURLWithPath: desk.list))
    #expect(report.places(isPending: true) == [.init(card: "Browser caches", file: "Chrome cache"): ["/a/Google/Chrome/Big", "/a/Google/Chrome/Small"], .init(card: "Temporary folders", file: "Fix the login"): [room.path], .init(card: "Docker data", file: "Docker data"): [there]])
    #expect(report.places(isPending: false).count == 2, "Mole's list is the one of the last scan")
}

@Test func onlyFoldersOfATemporaryPlaceCanGo() throws {
    let desk = try Desk(), call = desk.yourCall(), room = try desk.room("111111111111", talk: talk).path
    #expect(call.canGo("Temporary folders", room) && call.canGo("Unsaved drafts", room))
    for path in [(room as NSString).deletingLastPathComponent, room + "/scratchpad", desk.home, "\(desk.home)/dev"] { #expect(!call.canGo("Temporary folders", path)) }
    try desk.project("web", copies: ["search"])
    #expect(call.canGo("Finished copies", "\(desk.home)/dev/web/.claude/worktrees/search") && !call.canGo("Finished copies", "\(desk.home)/dev/web"), "never the project itself")
}

@MainActor @Test func aLeftoverGoesOnceItsConversationIsOver() async throws {
    let desk = try Desk(), room = try desk.room("111111111111", talk: talk), still = try desk.room("222222222222", talk: other)
    let model = try await desk.model("", found: [room, still]), card = try #require(model.report?.block(.leftovers)?.rows.first)
    #expect(card.name == "Temporary folders" && card.files?.count == 2 && model.selection.isDisjoint(with: card.picks))
    // Taken up again after the scan.
    try desk.goOn(other)
    model.toggle(card.picks); model.apply()
    try await wait { !model.isRunning }
    let r = try #require(model.report)
    #expect(desk.order == ["mole", "trash 111111111111"] && FileManager.default.fileExists(atPath: still.path))
    #expect(r.block(.binned)?.bytes == 5000 && r.block(.undone)?.rows.first?.text == "It changed since the scan. Scan again.")
}

@MainActor @Test func whatWasNotChosenIsKept() async throws {
    let desk = try Desk(), room = try desk.room("111111111111", talk: talk), model = try await desk.model("", found: [room])
    model.apply()
    try await wait { !model.isRunning }
    #expect(desk.order == ["mole"] && model.report?.block(.kept)?.rows.map(\.name) == ["Temporary folders"] && model.report?.block(.leftovers) == nil)
    let again = try JSONDecoder().decode([Report].self, from: Data(contentsOf: desk.url.appending(path: "reports.json")))
    #expect(again.first?.block(.leftovers)?.rows.first?.picks.count == 1, "the scan is still there after a restart")
}

@MainActor @Test func unsavedDraftsAskFirst() async throws {
    let desk = try Desk(), room = try desk.room("111111111111", talk: talk, repo: true), model = try await desk.model("", found: [room])
    #expect(model.report?.block(.leftovers) == nil)
    let card = try #require(model.report?.block(.yours)?.rows.first)
    #expect(card.name == "Unsaved drafts" && card.files?.map(\.name) == ["Fix the login"])
    model.toggle(card.picks); try await wait { model.question != nil }
    #expect(model.question?.text == "It holds a project, with work that exists nowhere else." && model.selection.isDisjoint(with: card.picks))
    model.include(try #require(model.question)); model.question = nil
    // One more project since the question.
    try desk.folder("../tmp/claude-501/s/111111111111/more"); try desk.git("init", "-q", in: "../tmp/claude-501/s/111111111111/more")
    model.apply(); try await wait { !model.isRunning }
    #expect(model.report?.block(.undone)?.rows.first?.text == "It changed since you checked it. Scan again." && FileManager.default.fileExists(atPath: room.path))
}

@Test func draftsGoWhenTheUserSaidSo() async throws {
    let desk = try Desk(), call = desk.yourCall(), room = try desk.room("111111111111", talk: talk, repo: true)
    let row = try #require(await call.sort([room], []).yours.first), told = await call.question(row, row.picks).told
    #expect(await call.move([row], told: [:]).moved.isEmpty, "never without the question")
    try desk.goOn(talk)
    #expect(await call.move([row], told: told).moved.isEmpty, "it goes on")
    let now = await call.question(row, row.picks)
    #expect(now.text == "Its conversation in Claude still works in this folder.")
    #expect(await call.move([row], told: now.told).moved.isEmpty)
    try FileManager.default.removeItem(atPath: "\(desk.home)/.claude/sessions/1.json")
    #expect(await call.move([row], told: told).moved.count == 1 && desk.order == ["trash 111111111111"])
}

@Test func whatExistsOnlyThereStaysAndNothingIsHalfMoved() async throws {
    let desk = try Desk(), call = desk.yourCall()
    try desk.project("web", copies: ["fix-login"])
    let path = "dev/web/.claude/worktrees/fix-login"
    try Data(".env\nlocked\n".utf8).write(to: URL(fileURLWithPath: "\(desk.home)/dev/web/.git/info/exclude"))
    try Data("key".utf8).write(to: URL(fileURLWithPath: "\(desk.home)/\(path)/.env"))
    let row = try #require(await call.sort([desk.copy("fix-login")], []).leftovers.first)
    // The Trash takes the first files, then refuses one.
    try desk.folder("\(path)/zlocked"); try Data("two\n".utf8).write(to: URL(fileURLWithPath: "\(desk.home)/\(path)/zlocked/a.txt"))
    try desk.git("add", ".", in: path); try desk.git("commit", "-q", "-m", "More", in: path); try desk.git("merge", "-q", "fix-login", in: "dev/web")
    #expect(await call.move([row], told: [:]).refused.first?.text == CocoaError(.fileWriteNoPermission).localizedDescription)
    #expect(desk.exists("\(path)/notes.txt") && desk.exists("\(path)/.git") && desk.exists("\(path)/.env"), "all of it is back")
    try desk.git("rm", "-rq", "zlocked", in: path); try desk.git("commit", "-q", "-m", "Less", in: path); try desk.git("merge", "-q", "fix-login", in: "dev/web")
    #expect(await call.move([row], told: [:]).moved.count == 1)
    #expect(desk.exists("\(path)/.env") && !desk.exists("\(path)/notes.txt"), "what exists only here stays")
}

@Test func everythingIsLookedAtAgainBeforeItMoves() async throws {
    let desk = try Desk(), there = try desk.folder(docker)
    try desk.project("web", copies: ["fix-login"])
    let call = desk.yourCall(), row = try #require(await call.cards(steps("  ⊙ AI agent worktrees · 2GB · web · \(desk.home)/dev/web/.claude/worktrees\n")).first)
    let told = await call.question(row, row.picks).told
    // An agent is still at work in it.
    try desk.change("dev/web/.claude/worktrees/fix-login")
    #expect(await call.move([row], told: told).refused.first?.text == "It changed since you checked it. Scan again.")
    #expect(await call.move([row], told: [:]).moved.isEmpty, "never without the question")
    let docker = await call.cards(steps("  ⊙ Docker Desktop data · 8.61GB · \(there)\n"))
    desk.apps.open("com.docker.docker")
    #expect(await call.move(docker, told: [:]).refused.first?.text == "Docker is open. Quit it, then scan again.")
    desk.apps.close("com.docker.docker")
    try FileManager.default.removeItem(atPath: there)
    #expect(await call.move(docker, told: [:]).refused.first?.text == "It’s no longer there.")
    #expect(desk.order.isEmpty && desk.exists("dev/web/.claude/worktrees/fix-login"))
}

@MainActor @Test(arguments: [("sleep 300", true), ("exit 1", false), ("trap '' TERM; sleep 0.5; echo =====; echo 'Removed: 1.42GB'; echo =====", true)]) func nothingGoesToTheTrashWhenMoleStops(end: String, isStopped: Bool) async throws {
    let desk = try Desk(), there = try desk.folder(docker)
    let model = try await desk.model("  ⊙ Docker Desktop data · 8.61GB · \(there)", end: end)
    try await desk.include(model, "Docker data"); model.apply()
    if isStopped { try await wait { model.run?.steps.isEmpty == false }; model.cancel() }
    try await wait { !model.isRunning }
    let r = try #require(model.report)
    #expect(desk.order == ["mole"] && desk.exists(docker) && r.stop != nil)
    #expect(r.block(.undone)?.rows.map(\.name) == ["Docker data"] && r.block(.binned) == nil && r.block(.removed) != nil)
}
