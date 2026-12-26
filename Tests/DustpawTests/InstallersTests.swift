import Foundation
import Testing
@testable import Dustpaw

extension ToolMac {
    /// An installer that writes down what it was asked, then does what `then` says.
    func installer(_ path: String, _ then: String = "") throws {
        try write(path, "#!/bin/sh\necho \"$(basename \"$0\") $*\" >> \"$HOME/asked\"\n\(then)\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: at(path).path)
    }
    /// What the installers were asked, in order.
    var asked: [String] { ((try? String(contentsOf: at("~/asked"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    func removal(_ name: String) throws -> Way { try one(name).removal(starter) }
    var starter: Starter { Starter(home: home, root: root) }
    func brew(_ then: String = "") throws { try installer("opt/homebrew/bin/brew", then) }
}

@Test func eachToolLeavesItsOwnWay() throws {
    let mac = try ToolMac()
    try mac.formula("jq", note: "{}"); try mac.formula("ffmpeg", note: "{}"); try mac.formula("subtitles", note: #"{"runtime_dependencies":[{"full_name":"ffmpeg"}]}"#); try mac.formula("mole", note: "{}")
    try mac.write("~/.npm-global/lib/node_modules/server/package.json", #"{"bin":{"server":"x"}}"#)
    try mac.write("~/.local/share/uv/tools/voice/uv-receipt.toml", "")
    try mac.write("~/.cargo/.crates2.json", #"{"installs":{"search 1.0 (x)":{"bins":["sr"]}}}"#)
    for path in ["~/.cargo/bin/sr", "~/.cargo/bin/rustup", "~/go/bin/site"] { try mac.program(path) }
    try mac.library("~/Library/Python/3.9/lib/python/site-packages", "pillow")
    try mac.write("Library/Developer/CommandLineTools/Library/Frameworks/Python3.framework/Versions/3.9")
    #expect(try mac.removal("jq") == .copy("brew uninstall jq"), "nothing here to start")
    try mac.brew()
    for path in ["~/.npm-global/bin/npm", "~/.local/bin/uv", "~/.cargo/bin/cargo"] { try mac.installer(path) }
    #expect(try mac.removal("jq") == .run(mac.at("opt/homebrew/bin/brew"), ["uninstall", "jq"]))
    #expect(try mac.removal("server") == .run(mac.at("~/.npm-global/bin/npm"), ["uninstall", "-g", "--prefix", mac.at("~/.npm-global").path, "server"]))
    #expect(try mac.removal("voice") == .run(mac.at("~/.local/bin/uv"), ["tool", "uninstall", "voice"]) && mac.removal("search") == .run(mac.at("~/.cargo/bin/cargo"), ["uninstall", "search"]))
    #expect(try mac.removal("site") == .trash([mac.at("~/go/bin/site")]))
    #expect(try mac.removal("rustup") == .copy("rustup self uninstall"), "it takes every Rust program with it")
    #expect(try mac.removal("Python 3.9 libraries") == .copy("/usr/bin/python3 -m pip uninstall pillow"), "a script may need them")
    #expect(try mac.removal("mole") == .never && mac.removal("ffmpeg") == .never, "Homebrew keeps what another tool needs")
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: mac.at("opt/homebrew/Cellar").path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mac.at("opt/homebrew/Cellar").path) }
    #expect(try mac.removal("jq") == .copy("brew uninstall jq"), "the administrator’s folder")
}

@MainActor private func desk(_ mac: ToolMac) -> (installers: Installers, trash: Trash) {
    let ai = AIModel(home: mac.home, root: mac.root)
    let trash = Trash(files: FilesModel(home: mac.home, places: [], apps: []), ai: ai) { item in
        let there = mac.at("~/bin-\(item.lastPathComponent)"); try FileManager.default.moveItem(at: item, to: there); return there
    }
    return (Installers(ai: ai, trash: trash), trash)
}

@MainActor @Test func installersRunOneAfterTheOther() async throws {
    let mac = try ToolMac()
    for name in ["jq", "tree"] { try mac.formula(name, note: "{}") }
    try mac.program("~/go/bin/site")
    // The second one would see the first one still at work.
    try mac.brew(#"[ -e "$HOME/busy" ] && echo together >> "$HOME/asked"; touch "$HOME/busy"; sleep 0.1; rm "$HOME/busy"; rm -r "$(dirname "$0")/../Cellar/$2""#)
    let (installers, trash) = desk(mac)
    installers.remove(try ["jq", "site", "tree"].map(mac.one))
    let plan = try #require(installers.plan)
    #expect(plan.orders.map(\.name) == ["jq", "site", "tree"] && mac.asked.isEmpty, "nothing starts before the yes")
    await installers.go(plan)
    #expect(mac.asked == ["brew uninstall jq", "brew uninstall tree"] && mac.all().isEmpty && installers.plan == nil)
    #expect(trash.note?.text == "3 tools are gone, one of them to the Trash." && trash.note?.undo != nil && mac.at("~/bin-site").isThere)
}

@MainActor @Test func aFailureIsNeverCalledDone() async throws {
    let mac = try ToolMac()
    for name in ["jq", "tree", "wget"] { try mac.formula(name, note: "{}") }
    try mac.brew(#"case $2 in jq) echo "Working…"; echo "Error: jq is in use" >&2; echo "Close it first." >&2; exit 1;; tree) echo "All good";; *) rm -r "$(dirname "$0")/../Cellar/$2";; esac"#)
    let (installers, trash) = desk(mac)
    installers.remove(try ["jq", "tree", "wget"].map(mac.one))
    await installers.go(try #require(installers.plan))
    let ids = try #require(installers.plan).orders.map(\.id)
    #expect(installers.steps[ids[0]] == .failed("Error: jq is in use\nClose it first."))
    #expect(installers.steps[ids[1]] == .failed("Homebrew says it is done, but it is still there.") && installers.steps[ids[2]] == .done)
    #expect(mac.all().map(\.name) == ["jq", "tree"] && trash.note == nil, "the page stays, to read why")
}

@MainActor @Test func stoppingWaitsForTheOneAtWork() async throws {
    let mac = try ToolMac()
    for name in ["jq", "tree"] { try mac.formula(name, note: "{}") }
    try mac.brew(#"sleep 0.4; rm -r "$(dirname "$0")/../Cellar/$2""#)
    let (installers, _) = desk(mac)
    installers.remove(try ["jq", "tree"].map(mac.one))
    let plan = try #require(installers.plan)
    async let end: Void = installers.go(plan)
    while !installers.isRunning { await Task.yield() }
    installers.stop()
    await end
    #expect(mac.all().map(\.name) == ["tree"] && mac.asked == ["brew uninstall jq"] && installers.plan == nil)
}

@MainActor @Test func aGroupLeavesWhatIsWorthAQuestion() throws {
    let mac = try ToolMac(), old = Date.now.addingTimeInterval(-400 * 86400)
    try mac.brew()
    func tool(_ name: String, _ installer: Program.Installer? = .homebrew, _ change: (inout Program) -> Void = { _ in }) -> Program {
        var one = Program(name: name, installer: installer, file: mac.at("opt/homebrew/Cellar/\(name)"), installed: old, use: .last(old), command: "brew uninstall \(name)"); change(&one); return one
    }
    try mac.write("opt/homebrew/Cellar/x")
    let all = [tool("jq"), tool("used") { $0.use = .last(.now) }, tool("video") { ($0.neededBy, $0.command) = (["subtitles"], nil) }, tool("pillow", .pip) { $0.command = "/usr/bin/python3 -m pip uninstall pillow" }, tool("loose", nil) { ($0.items, $0.command) = ([$0.file], nil) }]
    let plan = Installers.unused(all, sizes: [all[0].id: 5], mac.starter)
    #expect(plan.orders.map(\.name) == ["jq"] && plan.orders[0].bytes == 5)
    #expect(plan.stays.map { "\($0.name): \($0.why)" } == ["video: Needed by subtitles.", "pillow: Open it to copy its command.", "loose: Nobody knows what installed it."])
}

@Test func aPluginLeavesWithClaudeCode() throws {
    let mac = try ToolMac()
    for name in ["kit", "team"] { try mac.write("~/.claude/plugins/cache/shop/\(name)/1/.claude-plugin/plugin.json", "{}") }
    func path(_ name: String) -> String { mac.at("~/.claude/plugins/cache/shop/\(name)/1").path }
    try mac.write("~/.claude/plugins/installed_plugins.json", #"{"plugins":{"kit@shop":[{"scope":"user","installPath":"\#(path("kit"))"}],"team@shop":[{"scope":"project","installPath":"\#(path("team"))"}]}}"#)
    try mac.installer("~/.local/bin/claude")
    let gear = Toolbox(home: mac.home).own().gear.filter { $0.kind == .plugin }, kit = try #require(gear.first { $0.name == "kit" }), team = try #require(gear.first { $0.name == "team" })
    #expect(kit.removal(mac.starter) == .run(mac.at("~/.local/bin/claude"), ["plugin", "uninstall", "--scope", "user", "kit@shop"]))
    #expect(team.removal(mac.starter) == .never, "it belongs to a project")
}

private let real = ProcessInfo.processInfo.environment["DUSTPAW_REAL_TOOLS"]
/// With the real Homebrew, on a machine made for tests: never on someone’s Mac.
@MainActor @Test(.enabled(if: real != nil)) func theRealInstallerDeletes() async throws {
    let mac = try ToolMac(), home = ProcessInfo.processInfo.environment["DUSTPAW_REAL_HOME"].map { URL(fileURLWithPath: $0) } ?? mac.home, wanted = Set((real ?? "").split(separator: " ").map(String.init))
    let ai = AIModel(home: home), installers = Installers(ai: ai, trash: Trash(files: FilesModel(home: home, places: [], apps: []), ai: ai) { $0 })
    func found() -> [Program] { Programs(home: home).all().filter { wanted.contains($0.name) } }
    let tools = found()
    #expect(Set(tools.map(\.name)) == wanted)
    // Only its installer goes online.
    let answers = await Updates(starter: ai.starter, ask: { _ in throw URLError(.notConnectedToInternet) }).all(tools, [], [])
    for one in tools { #expect(answers[one.key] == .version(one.version ?? ""), "\(one.name), just installed") }
    installers.remove(tools)
    let plan = try #require(installers.plan)
    #expect(plan.orders.count == tools.count)
    await installers.go(plan)
    #expect(found().isEmpty && installers.plan == nil, "\(installers.steps)")
    // The page says that what came along leaves too.
    if wanted.contains("fortune") { #expect(["/opt/homebrew", "/usr/local"].allSatisfy { !FileManager.default.fileExists(atPath: $0 + "/Cellar/recode") }) }
    print("REAL", plan.orders.map { "\($0.by ?? "") \($0.name) \(installers.steps[$0.id].map { "\($0)" } ?? "")" })
}
