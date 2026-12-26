import Foundation
import Testing
@testable import Dustpaw

private extension ToolMac {
    func languages(_ gear: [Gear] = [], _ users: Programs.Users = .init()) -> [Program] { Programs(home: home, root: root).languages(gear, for: users) }
    func language(_ title: String, _ users: Programs.Users = .init()) throws -> Program { try #require(languages([], users).first { $0.title == title }, "\(title)") }
    /// A Python of uv, and the link it keeps to the last of its series.
    func python(_ version: String, ran: Double? = nil) throws {
        let folder = "~/.local/share/uv/python/cpython-\(version)-macos-aarch64-none", series = version.split(separator: ".").prefix(2).joined(separator: ".")
        try program(folder + "/bin/python\(series)", ran: ran); try link(folder + "/bin/python3", to: folder + "/bin/python\(series)")
        try? FileManager.default.removeItem(at: at("~/.local/share/uv/python/cpython-\(series)-macos-aarch64-none"))
        try link("~/.local/share/uv/python/cpython-\(series)-macos-aarch64-none", to: folder)
    }
    func environment(_ folder: String, of python: String) throws { try write(folder + "/pyvenv.cfg", "home = \(at(python).path)\nversion_info = 3.12\n") }
}
private let uv = "~/.local/share/uv/python/"

@Test func eachVersionOfEachLanguage() throws {
    let mac = try ToolMac()
    try mac.python("3.12.13"); try mac.python("3.13.12+freethreaded"); try mac.program("~/.nvm/versions/node/v22.1.0/bin/node"); try mac.program("~/.pyenv/versions/3.11.2/bin/python3"); try mac.program("~/.rbenv/versions/3.3.0/bin/ruby")
    try mac.program("~/.local/share/fnm/node-versions/v20.0.0/installation/bin/node"); try mac.program("~/.local/share/mise/installs/node/18.1.0/bin/node"); try mac.link("~/.local/share/mise/installs/node/18", to: "~/.local/share/mise/installs/node/18.1.0")
    try mac.program("~/.asdf/installs/golang/1.22.1/go/bin/go"); try mac.write("~/.local/share/mise/installs/jq/1.7/bin/jq")
    try mac.program("~/.rustup/toolchains/stable-aarch64-apple-darwin/bin/cargo"); try mac.write("~/.rustup/toolchains/stable-aarch64-apple-darwin/lib/rustlib/multirust-channel-manifest.toml", "[pkg.other]\nversion = \"9\"\n\n[pkg.rust]\nversion = \"1.90.0 (abc 2026-01-01)\"\n")
    try mac.program("Library/Frameworks/Python.framework/Versions/3.10/bin/python3"); try mac.program("usr/local/go/bin/go"); try mac.write("usr/local/go/VERSION", "go1.23.4\ntime 2026\n")
    try mac.program("Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home/bin/java"); try mac.write("Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home/release", "IMPLEMENTOR=\"X\"\nJAVA_VERSION=\"21.0.2\"\n")
    try mac.program("usr/local/bin/node"); try mac.write("usr/local/include/node/node_version.h", "#define NODE_MAJOR_VERSION 24\n#define NODE_MINOR_VERSION 2\n#define NODE_PATCH_VERSION 1\n")
    try mac.write("~/.pyenv/versions/half/readme")
    try mac.formula("python@3.14", "3.14.1_2", note: #"{"installed_on_request":false}"#, commands: ["python3.14"]); try mac.formula("yt", note: #"{"runtime_dependencies":[{"full_name":"python@3.14"}]}"#)
    #expect(mac.languages().map { "\($0.title), \($0.installer?.rawValue ?? "nobody")" }.sorted() == [
        "Go 1.22.1, asdf", "Go 1.23.4, nobody", "Java 21.0.2, nobody", "Node.js 18.1.0, mise", "Node.js 20.0.0, fnm", "Node.js 22.1.0, nvm", "Node.js 24.2.1, nobody",
        "Python 3.10, nobody", "Python 3.11.2, pyenv", "Python 3.12.13, uv", "Python 3.13.12+freethreaded, uv", "Python 3.14.1, Homebrew", "Ruby 3.3.0, rbenv", "Rust 1.90.0, rustup"], "neither a link, nor an empty folder, nor jq")
    #expect(mac.all().map(\.name) == ["yt"], "none of them is a tool too")
    #expect(try mac.language("Python 3.14.1").neededBy == ["yt"] && mac.language("Python 3.14.1").command == nil)
}

@Test func eachVersionLeavesItsOwnWay() throws {
    let mac = try ToolMac()
    try mac.python("3.12.13"); try mac.program("~/.nvm/versions/node/v22.1.0/bin/node"); try mac.program("~/.rustup/toolchains/1.75.0-aarch64-apple-darwin/bin/cargo"); try mac.program("~/.asdf/installs/nodejs/18.1.0/bin/node"); try mac.program("~/.local/share/mise/installs/go/1.22.1/bin/go")
    try mac.write("~/.rustup/toolchains/1.75.0-aarch64-apple-darwin/lib/rustlib/multirust-channel-manifest.toml", "[pkg.rust]\nversion = \"1.75.0 (x)\"\n")
    for name in ["~/.local/bin/uv", "~/.cargo/bin/rustup"] { try mac.installer(name) }
    func removal(_ title: String) throws -> Way { try mac.language(title).removal(mac.starter) }
    #expect(try removal("Python 3.12.13") == .run(mac.at("~/.local/bin/uv"), ["python", "uninstall", "cpython-3.12.13-macos-aarch64-none"]))
    #expect(try removal("Rust 1.75.0") == .run(mac.at("~/.cargo/bin/rustup"), ["toolchain", "uninstall", "1.75.0-aarch64-apple-darwin"]))
    #expect(try removal("Node.js 22.1.0") == .copy("nvm uninstall v22.1.0"), "nvm only lives in a terminal")
    #expect(try removal("Node.js 18.1.0") == .copy("asdf uninstall nodejs 18.1.0") && removal("Go 1.22.1") == .copy("mise uninstall go@1.22.1"))
}

/// Deleting it would break each of them, even one nobody opened for a year.
@Test func whatCountsOnAVersionKeepsIt() throws {
    let mac = try ToolMac(), old = -200.0 * 86_400
    for version in ["3.11.9", "3.12.11", "3.12.13", "3.13.12"] { try mac.python(version, ran: old) }
    #expect(try mac.language("Python 3.11.9").command != nil)
    try mac.environment("~/.local/share/uv/tools/black", of: uv + "cpython-3.12-macos-aarch64-none/bin"); try mac.environment("~/code/shop-app/.venv", of: uv + "cpython-3.12.11-macos-aarch64-none/bin"); try mac.environment("~/lab", of: uv + "cpython-3.12.13-macos-aarch64-none/bin"); try mac.environment("~/other/venv", of: "~/gone/bin")
    try mac.write("~/code/api/.python-version", "# for all\n3.13\n"); try mac.write("~/code/site/.nvmrc", "v22\n"); try mac.write("~/code/fast/rust-toolchain.toml", "[toolchain]\nchannel = \"stable\"\ntargets = [\"wasm32-unknown-unknown\"]\n")
    for version in ["22.1.0", "22.9.0", "20.1.0"] { try mac.program("~/.nvm/versions/node/v\(version)/bin/node") }
    let users = Programs.Users(environments: ["code/shop-app/.venv", "lab", "other/venv"].map { mac.at("~/" + $0).path }, projects: ["api", "site", "fast"].map { ($0, mac.at("~/code/\($0)")) })
    func needs(_ title: String) throws -> [String] { try mac.language(title, users).neededBy }
    #expect(try needs("Python 3.12.13") == ["black", "lab"] && needs("Python 3.12.11") == ["shop-app"] && needs("Python 3.13.12") == ["api"] && needs("Python 3.11.9") == [])
    #expect(try needs("Node.js 22.9.0") == ["site"] && needs("Node.js 22.1.0") == [] && needs("Node.js 20.1.0") == [], "the last of the series it asks for")
    let kept = try mac.language("Python 3.12.13", users)
    #expect(kept.state() == .inUse && kept.command == nil && kept.removal(mac.starter) == .never)
}

/// What npm put in a version of Node leaves with it.
@Test func aNodeWithToolsInsideStays() throws {
    let mac = try ToolMac(), node = "~/.nvm/versions/node/v22.1.0"
    try mac.program(node + "/bin/node"); try mac.write(node + "/lib/node_modules/npm/package.json", "{}"); try mac.write(node + "/lib/node_modules/@shop/kit/package.json", "{}")
    let one = try mac.language("Node.js 22.1.0")
    #expect(one.neededBy == ["@shop/kit"] && one.command == nil)
    #expect(one.weighed.map { $0.path.dropFirst(one.file.path.count) } == ["/bin", "/lib/node_modules/npm"], "each byte is counted once")
}

@Test func whatComesFromAppleStays() throws {
    let mac = try ToolMac(), tools = "Library/Developer/CommandLineTools"
    try mac.program(tools + "/Library/Frameworks/Python3.framework/Versions/3.9/bin/python3"); try mac.program(tools + "/usr/bin/swift-frontend"); try mac.write(tools + "/usr/bin/git"); try mac.write(tools + "/usr/lib/swift/x")
    try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": "3.9.6"], format: .xml, options: 0).write(to: { try mac.write($0); return mac.at($0) }(tools + "/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Info.plist"))
    try mac.write(tools + "/usr/lib/swift/pm/ManifestAPI/PackageDescription.swiftmodule/arm64.swiftinterface", "// swift-compiler-version: Apple Swift version 6.4.4 effective-5.10 (x)\n")
    #expect(mac.languages().map(\.title).sorted() == ["Python 3.9.6", "Swift 6.4.4"])
    for one in mac.languages() { #expect(one.installer == .apple && one.state() == .inUse && one.removal(mac.starter) == .never && !one.canUpdate) }
    #expect(try mac.language("Swift 6.4.4").weighed.map(\.lastPathComponent) == ["swift", "swift-frontend"], "the rest is not Swift")
}

/// From 3.13.11 to 3.13.12, never to 3.14: a project may count on it.
@Test func updatesStayInTheirSeries() async throws {
    let mac = try ToolMac()
    for version in ["3.12.10", "3.12.11", "3.13.12"] { try mac.python(version) }
    try mac.formula("node", "24.1.0", note: "{}", commands: ["node"]); try mac.formula("python@3.14", "3.14.1", note: "{}", commands: ["python3.14"])
    try mac.brew(#"[ "$1" = outdated ] && echo '{"formulae":[{"name":"node","current_version":"25.0.0"},{"name":"python@3.14","current_version":"3.14.2"}]}'; exit 0"#)
    try mac.installer("~/.local/bin/uv", #"echo '[{"version":"3.14.3","variant":"default","implementation":"cpython"},{"version":"3.13.12","variant":"default","implementation":"cpython"},{"version":"3.12.14","variant":"freethreaded","implementation":"cpython"},{"version":"3.12.13","variant":"default","implementation":"cpython"},{"version":"3.12.20","variant":"default","implementation":"pypy"}]'"#)
    let all = mac.languages(), answers = await Updates(starter: mac.starter, ask: { _ in Issue.record("uv and Homebrew know"); return nil }).all(all, [], [])
    let newest = answers.compactMapValues { if case .version(let version) = $0 { Newest(version: version, date: .now) } else { nil } }
    #expect(Dictionary(uniqueKeysWithValues: all.map { ($0.title, $0.newer(newest)) }) == ["Python 3.12.10": nil, "Python 3.12.11": "3.12.13", "Python 3.13.12": nil, "Node.js 24.1.0": nil, "Python 3.14.1": "3.14.2"])
    #expect(try answers[mac.language("Python 3.13.12").key] == .cantTell, "an old uv does not know the last ones: never called up to date")
    #expect(try mac.language("Python 3.12.11").update(to: "3.12.13", mac.starter) == .run(mac.at("~/.local/bin/uv"), ["python", "upgrade", "3.12"]))
}

/// uv keeps the old one next to the new one.
@MainActor @Test func aLanguageIsUpdatedThenReadAgain() async throws {
    let mac = try ToolMac()
    try mac.python("3.12.11")
    try mac.installer("~/.local/bin/uv", "mkdir -p \"$HOME/.local/share/uv/python/cpython-3.12.13-macos-aarch64-none/bin\"; echo x > \"$HOME/.local/share/uv/python/cpython-3.12.13-macos-aarch64-none/bin/python3\"")
    let ai = AIModel(home: mac.home, root: mac.root), installers = Installers(ai: ai, trash: Trash(files: FilesModel(home: mac.home, places: [], apps: []), ai: ai) { $0 }), one = try mac.language("Python 3.12.11")
    let plan = Installers.late([one], [], [one.key: Newest(version: "3.12.13", date: .now)], mac.starter)
    #expect(plan.orders.map(\.name) == ["Python 3.12.11"])
    await installers.go(plan)
    #expect(mac.asked == ["uv python upgrade 3.12"] && installers.steps[one.id] == .done, "\(installers.steps)")
}

@MainActor @Test func languagesHaveTheirBlock() async throws {
    let mac = try ToolMac()
    try mac.python("3.12.13"); try mac.python("3.11.2"); try mac.formula("jq", note: "{}"); try mac.formula("go", "1.24.1", note: "{}", commands: ["go"])
    let things = DevBlocks.things([], mac.all() + mac.languages(), [], [], sizes: [:], owners: [:]), page = DevBlocks.tree(things, .family)
    #expect(page.parts.map(\.name) == ["Command line", "Languages"] && page.parts[1].line == "3 versions.")
    #expect(page.parts[1].parts.map(\.name).sorted() == ["Go", "Python"] && page.parts[1].parts.allSatisfy { DevBlocks.opens($0) == .languages && $0.noun == "version" && !$0.about.isEmpty })
    // Whether something counts on them is only known once the home folder has been read.
    let ai = AIModel(home: mac.home, root: mac.root)
    ai.open()
    while ai.isReading { try await Task.sleep(for: .milliseconds(20)) }
    #expect(ai.programs?.map(\.name) == ["jq"])
    try mac.environment("~/code/shop-app/.venv", of: uv + "cpython-3.11.2-macos-aarch64-none/bin")
    ai.open([Piece(path: mac.at("~/code/shop-app/.venv").path, kind: .build, bytes: 1, changed: .now)])
    while ai.isReading { try await Task.sleep(for: .milliseconds(20)) }
    #expect(ai.programs?.first { $0.title == "Python 3.11.2" }?.neededBy == ["shop-app"] && ai.programs?.count == 4)
}

@Test func whoAskedForAPython() throws {
    let mac = try ToolMac()
    try mac.python("3.12.13"); try mac.python("3.11.2")
    var traces = Traces()
    traces.read("cd /tmp && uv python install 3.12", in: nil, on: .now)
    #expect(try Owner(mac.language("Python 3.12.13"), traces) == .tool(.claude) && Owner(mac.language("Python 3.11.2"), traces) == .unknown)
}
