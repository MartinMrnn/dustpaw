import Foundation
import Testing
@testable import Dustpaw

private let home = URL(fileURLWithPath: "/Users/ada")
private func one(_ kind: Leftover.Kind, _ path: String, _ name: String, _ bytes: Int, _ state: Block.State, owner: Owner = .tool(.claude), added: Date = .now, stays: [String] = [], kept: Int = 0, site: String? = nil) -> Leftover {
    Leftover(kind: kind, path: path, name: name, root: path, owner: owner, bytes: bytes, added: added, changed: added, state: state, stays: stays, kept: kept, site: site)
}
private func program(_ name: String, _ use: Program.Use, neededBy: [String] = []) -> Program { Program(name: name, installer: .homebrew, file: home.appending(path: name), installed: .now - 200 * 86_400, use: use, neededBy: neededBy) }

@Test func aPageByFamilyThenByOwner() throws {
    let talk = Conversation(tool: .codex, key: "1", title: "Login", folder: nil, started: nil, used: .now - 900 * 86_400, bytes: 700, file: home.appending(path: "1.jsonl"))
    let leftovers = [one(.copy, "/a/1", "shop", 500, .unused), one(.copy, "/a/2", "shop", 300, .unused, owner: .tool(.codex)), one(.copy, "/b/1", "blog", 100, .inUse), one(.project, "/old", "old", 200, .unused, owner: .you, site: "GitHub"),
                     one(.project, "/shop", "shop", 50, .inUse, owner: .you), one(.project, "/alone", "alone", 20, .unknown, owner: .unknown), one(.build, "/shop/target", "shop", 400, .unused), one(.temporary, "/tmp/1", "Login", 10, .unknown)]
    let programs = [program("jq", .last(.now)), program("wget", .last(.now - 100 * 86_400)), program("glib", .unknown)]
    let things = DevBlocks.things(leftovers, programs, [talk], [], sizes: [programs[0].id: 5, programs[1].id: 6, programs[2].id: 7], owners: [programs[0].id: .tool(.claude)])
    let page = DevBlocks.tree(things, .family)
    #expect(page.parts.map(\.name) == ["Projects", "Command line", "Conversations"], "an empty family is left out")
    let projects = page.parts[0], tools = page.parts[1], talks = page.parts[2]
    #expect(projects.line == "3\u{A0}projects, 3\u{A0}AI\u{A0}copies." && tools.line == "3 tools." && talks.line == "1 of them.")
    #expect(projects.parts.map(\.name) == ["Copies made by AI", "Build files", "Finished, on GitHub", "You work on these", "May exist only here", "Temporary folders"])
    #expect(projects.parts[0].parts.map(\.name) == ["shop", "blog"] && projects.slices(.unused).map(\.noun) == ["copy", "folder", "project"])
    #expect(projects.marks == [.tool(.claude), .tool(.codex), .you, .unknown] && tools.sizes == [.inUse: 5, .unused: 6, .unknown: 7])
    #expect(talks.sizes == [.inUse: 700], "a conversation is never called unused, even an old one")
    #expect(DevBlocks.opens(projects.parts[0].parts[0]) == .copies && DevBlocks.opens(tools.parts[0]) == .tools && DevBlocks.opens(page) == nil)
    let owners = DevBlocks.tree(things, .owner)
    #expect(owners.parts.map(\.name) == ["Claude Code", "Codex", "You", "No trace of an AI"], "biggest first, and nobody comes last")
    #expect(owners.bytes == page.bytes && owners.count == page.count, "the same things, cut another way")
    #expect(owners.parts[0].parts.map(\.name) == ["Copies made by AI", "Build files", "Temporary folders", "Command line"] && owners.parts[0].line == "2\u{A0}copies, 1\u{A0}folder.")
}

/// Whatever the pointer is on, a sentence says what it is: short enough for a small card.
@Test func eachBlockSaysWhatItIs() {
    let talks = Tool.allCases.map { Conversation(tool: $0, key: $0.rawValue, title: "Login", folder: nil, started: nil, used: .now, bytes: 7, file: home.appending(path: $0.rawValue)) }
    let leftovers = [one(.copy, "/a/1", "shop", 500, .unused), one(.project, "/old", "old", 200, .unused, owner: .you), one(.project, "/shop", "shop", 50, .inUse, owner: .unknown), one(.project, "/alone", "alone", 20, .unknown),
                     one(.build, "/shop/target", "shop", 400, .unused), one(.temporary, "/tmp/1", "Login", 10, .unknown)]
    let ways: [Program.Installer?] = [.homebrew, .npm, .pnpm, .bun, .uv, .pipx, .rust, .go, .pip, nil]
    let programs = ways.enumerated().map { Program(name: "tool\($0)", installer: $1, file: home.appending(path: "tool\($0)")) }
    let gear = Gear.Kind.allCases.map { Gear(kind: $0, name: $0.rawValue, file: home.appending(path: $0.rawValue), readers: [.init(tool: .claude)]) }
    let things = DevBlocks.things(leftovers, programs, talks, gear, sizes: [:], owners: [:])
    func all(_ block: Block) -> [Block] { block.parts + block.parts.flatMap(all) }
    for lens in DevBlocks.Lens.allCases {
        for block in all(DevBlocks.tree(things, lens)) { #expect(block.about.hasSuffix(".") && block.about.count <= 100, "\(block.id): \(block.about)") }
    }
    let projects = DevBlocks.tree(things, .family).parts[0]
    #expect(projects.slices(.inUse).map(\.about) == [projects.parts.first { $0.id == "projects" }?.about], "a slice says what it stands for")
    #expect(projects.slices(.unused, most: 2).map(\.about.isEmpty) == [false, true], "but not for several at once")
    let copies = projects.parts.first { $0.id == "copies" }?.parts.first
    #expect(copies?.slices(.unused).map(\.about) == ["Copies of shop."])
}

@Test func whatIsStillUsefulIsNotBlue() {
    #expect(program("a", .last(.now - 100 * 86_400), neededBy: ["b"]).state() == .inUse && program("a", .never).state() == .unused && program("a", .unknown).state() == .unknown)
}

@Test func aDossierSaysItAll() throws {
    let monday = try Date("2026-12-21T10:00:00Z", strategy: .iso8601), now = try Date("2026-12-26T18:00:00Z", strategy: .iso8601)
    let copies = (0..<14).map { one(.copy, "/c\($0)", "shop-app", 1_600_000_000, .unused, added: monday + Double($0 / 5) * 86_400, stays: $0 < 3 ? [".env", "notes"] : [], kept: $0 < 3 ? 50_000_000 : 0, site: "GitHub") }
    let all = try #require(Dossier(copies, now: now))
    #expect(all.question == "Claude Code made 14 copies of shop-app. Remove them?" && all.name == "14 copies of shop-app" && all.owner == .tool(.claude))
    #expect(all.story.map(\.when) == ["Monday", "Tuesday", "Wednesday", "Today"] && all.story[0].what == "5 copies, 8\u{00A0}GB" && all.story[3].what == "Nothing uses them")
    #expect(all.proofs == Removal(.copy, project: "shop-app", site: "GitHub").why)
    #expect(all.stays == ["Nothing changes in shop-app.", ".env and notes, which exist only here."] && all.kept == 150_000_000 && all.bytes == 14 * 1_600_000_000 - all.kept)
    // Some of them still serve: only the others are in question.
    let some = try #require(Dossier(copies.dropLast() + [one(.copy, "/x", "shop-app", 1, .inUse)], now: now))
    #expect(some.question == "Claude Code made 14 copies of shop-app. Remove the 13 nobody uses?" && some.ones.count == 13)
    #expect(Dossier([one(.copy, "/x", "shop-app", 1, .inUse), one(.copy, "/y", "shop-app", 1, .unknown)]) == nil, "in use, or nobody knows: no question")
    let old = try #require(Dossier([one(.project, "/p", "old", 5, .unused, owner: .you, added: monday - 400 * 86_400)], now: now))
    #expect(old.question == "old is finished. Remove it from this Mac?" && old.story.count == 3 && old.proofs[1] == "Nothing changed in it for 6 months." && old.stays.count == 1)
    // Years of build files still make four dates.
    let builds = try #require(Dossier((0..<6).map { one(.build, "/p\($0)/\($0 == 0 ? "target" : "node_modules")", "p\($0)", 5, .unused, owner: $0 == 0 ? .you : .tool(.claude), added: monday - Double($0) * 366 * 86_400) }, now: now))
    #expect(builds.story.map(\.when) == ["2023", "2024", "2025", "Today"] || builds.story.count == 4, "\(builds.story)")
    #expect(builds.question == "Build files of 6 projects. Remove them?" && builds.goes.first == "node_modules and target." && builds.goes.count == 3 && builds.owner == nil)
}

@Test func moreThanOneOfAKind() {
    #expect(count(2, "copy") == "2 copies" && count(1, "copy") == "1 copy" && count(3, "day") == "3 days" && count(0, "folder") == "0 folders")
}

/// A made-up home folder with its own Trash.
@MainActor private final class Mac {
    let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "dustpaw-\(UUID())")
    let ai: AIModel, trash: Trash
    init() throws {
        let bin = url.appending(path: ".Trash")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        ai = AIModel(home: url, root: url)
        trash = Trash(files: FilesModel(home: url), ai: ai) { item in
            let there = bin.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: item, to: there)
            return there
        }
    }
    deinit { try? FileManager.default.removeItem(at: url) }
    func write(_ path: String, _ text: String) throws {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }
    func git(_ arguments: String..., in folder: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: try #require(Repos.git))
        process.arguments = ["-C", url.appending(path: folder).path, "-c", "user.name=Ada", "-c", "user.email=ada@example.com", "-c", "commit.gpgsign=false"] + arguments
        process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        try process.run(); process.waitUntilExit()
        #expect(process.terminationStatus == 0, "\(arguments)")
    }
    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: url.appending(path: path).path) }
}

/// The example of the page, from the first reading to the way back.
@MainActor @Test func fourteenCopiesLeaveAndComeBack() async throws {
    let mac = try Mac(), copies = (1...14).map { "shop-app/.claude/worktrees/fix-\($0)" }
    try mac.write("shop-app/index.js", "one"); try mac.write("shop-app/.gitignore", ".env\n")
    try mac.git("init", "-q", "-b", "main", in: "shop-app")
    try mac.git("add", ".", in: "shop-app"); try mac.git("commit", "-q", "-m", "Start", in: "shop-app")
    for copy in copies { try mac.git("worktree", "add", "-q", "-b", String(copy.suffix(6)).replacing("/", with: ""), copy.replacing("shop-app/", with: ""), in: "shop-app") }
    try mac.write(copies[0] + "/.env", "KEY=1")
    // As if they had been there for a week.
    let week = Date.now - 7 * 86_400
    let pieces = (["shop-app"] + copies).map { Piece(path: mac.url.appending(path: $0).path, kind: .project, bytes: 1000, added: week, changed: week, hasGit: true) }
    mac.ai.open(pieces)
    for _ in 0..<200 where mac.ai.date == nil { try await Task.sleep(for: .milliseconds(50)) }
    var found = try #require(mac.ai.leftovers).filter { $0.kind == .copy }
    #expect(found.count == 14 && found.allSatisfy { $0.owner == .tool(.claude) && $0.state == .inUse }, "their last commit is a minute old: \(mac.ai.leftovers!.prefix(3))")
    // Nothing else says that time went by: only their dates do.
    for index in found.indices { found[index].changed = week }
    let ready = await mac.ai.again(found), dossier = try #require(Dossier(ready))
    #expect(dossier.question == "Claude Code made 14 copies of shop-app. Remove them?" && dossier.stays.last == ".env, which exists only here.")
    mac.trash.ask(dossier)
    #expect(copies.allSatisfy(mac.exists) && mac.trash.question?.name == "14 copies of shop-app", "nothing moves before a yes")
    // Someone goes back to work in one of them while the question is on screen.
    try mac.write(copies[1] + "/new.js", "x")
    let question = try #require(mac.trash.question)
    question.go()
    for _ in 0..<200 where mac.trash.note == nil { try await Task.sleep(for: .milliseconds(50)) }
    #expect(mac.exists(copies[1] + "/new.js") && mac.exists(copies[1] + "/index.js"), "it changed: it stays whole")
    #expect(mac.exists(copies[0] + "/.env") && !mac.exists(copies[0] + "/index.js"), "what exists only here has not moved")
    #expect(copies.dropFirst(2).allSatisfy { !mac.exists($0) } && mac.exists("shop-app/index.js"))
    #expect(mac.trash.note?.text.contains("1 changed in the meantime and stays here.") == true && mac.ai.leftovers?.filter { $0.kind == .copy }.count == 1)
    let undo = try #require(mac.trash.note?.undo)
    undo()
    #expect(copies.allSatisfy { mac.exists($0 + "/index.js") } && mac.ai.leftovers?.filter { $0.kind == .copy }.count == 14)
}
