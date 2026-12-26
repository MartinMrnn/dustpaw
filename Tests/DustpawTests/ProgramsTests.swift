import Foundation
import Testing
@testable import Dustpaw

/// A made-up Mac: a home folder, and a root for what is installed outside of it.
final class ToolMac {
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "dustpaw-\(UUID())")
    var home: URL { root.appending(path: "Users/ada") }
    init() throws { try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }

    /// "~/x" is in the home folder.
    func at(_ path: String) -> URL { path.hasPrefix("~/") ? home.appending(path: String(path.dropFirst(2))) : root.appending(path: path) }
    func write(_ path: String, _ text: String = "x") throws {
        try FileManager.default.createDirectory(at: at(path).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: at(path))
    }
    /// `ran` is in seconds after now. Nil: never since it is there.
    func program(_ path: String, ran: Double? = nil) throws {
        try write(path, "#!/bin/sh\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: at(path).path)
        let now = Date().timeIntervalSince1970, times = [timeval(tv_sec: Int(now + (ran ?? 0)), tv_usec: 0), timeval(tv_sec: Int(now), tv_usec: 0)]
        utimes(at(path).path, times)
    }
    func link(_ path: String, to target: String) throws {
        try FileManager.default.createDirectory(at: at(path).deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: at(path), withDestinationURL: at(target))
    }
    func library(_ folder: String, _ name: String, _ version: String = "1.0", asked: Bool = true) throws {
        let note = "\(folder)/\(name.replacingOccurrences(of: "-", with: "_"))-\(version).dist-info"
        try write(note + "/METADATA", "Metadata-Version: 2.1\nName: \(name)\nVersion: \(version)\nSummary: About \(name).\n\nName: not this one\n")
        if asked { try write(note + "/REQUESTED", "") }
    }
    func formula(_ name: String, _ version: String = "1.0", note: String, commands: [String] = [], ran: Double? = nil) throws {
        let keg = "opt/homebrew/Cellar/\(name)/\(version)"
        try write(keg + "/INSTALL_RECEIPT.json", note)
        try write(keg + "/.brew/\(name).rb", "class X < Formula\n  desc \"The \\\"\(name)\\\" tool\"\n  homepage \"https://example.com\"\nend\n")
        for command in commands { try program("\(keg)/bin/\(command)", ran: ran) }
    }
    func all(_ gear: [Gear] = []) -> [Program] { Programs(home: home, root: root).all(gear) }
    func one(_ name: String) throws -> Program { try #require(all().first { $0.name == name }) }
}

@Test func homebrewShowsWhatWasAskedFor() throws {
    let mac = try ToolMac()
    try mac.formula("video", "8.1", note: #"{"installed_on_request":true,"time":1766000000,"runtime_dependencies":[{"full_name":"codec"},{"full_name":"shop/tap/sound"}]}"#, commands: ["video", "probe"], ran: 7200)
    try mac.formula("video", "8.0", note: #"{"installed_on_request":true,"time":1760000000}"#, commands: ["video"])
    try mac.formula("codec", note: #"{"installed_on_request":false,"time":1766000000}"#); try mac.formula("sound", note: #"{"installed_as_dependency":true}"#)
    try mac.formula("subtitles", note: #"{"runtime_dependencies":[{"full_name":"video"},{"full_name":"codec"}]}"#, commands: ["subtitles"])
    try mac.formula("broken", note: "{ not json")
    try mac.formula("dustpaw", note: #"{"installed_on_request":true}"#)
    #expect(mac.all().map(\.name).sorted() == ["subtitles", "video"], "an old note without the word is shown")
    let video = try mac.one("video")
    #expect(video.version == "8.1" && video.commands == ["probe", "video"] && video.about == #"The "video" tool"# && video.others == 2 && video.neededBy == ["subtitles"])
    #expect(video.installed == Date(timeIntervalSince1970: 1_766_000_000) && video.command == nil && video.items.isEmpty && video.parts == nil, "Homebrew keeps what another one needs")
    guard case .last = video.use else { Issue.record("it ran two hours after"); return }
    #expect(try mac.one("subtitles").use == .never && mac.one("subtitles").command == "brew uninstall subtitles")
}

@Test func npmPnpmAndBun() throws {
    let mac = try ToolMac()
    func package(_ folder: String, _ json: String) throws { try mac.write(folder + "/package.json", json) }
    try package("~/.npm-global/lib/node_modules/server", #"{"version":"14.1","description":"A server.","bin":{"server":"bin/s.js","srv":"bin/s.js"}}"#); try mac.program("~/.npm-global/lib/node_modules/server/bin/s.js")
    try package("~/.npm-global/lib/node_modules/@shop/kit", #"{"version":"1.0","bin":"cli.js"}"#); try mac.program("~/.npm-global/lib/node_modules/@shop/kit/cli.js", ran: 7200)
    try package("usr/local/lib/node_modules/npm", #"{"bin":{"npm":"x"}}"#); try package("usr/local/lib/node_modules/corepack", "{}"); try package("usr/local/lib/node_modules/old", #"{"bin":{"old":"x"}}"#)
    try package("~/.nvm/versions/node/v22.1.0/lib/node_modules/inside", "{}"); try mac.write("~/.npm-global/lib/node_modules/empty/readme.md")
    try package("~/Library/pnpm/global/5", #"{"dependencies":{"paint":"^2","gone":"1"}}"#); try package("~/Library/pnpm/global/5/.pnpm/paint@2/node_modules/paint", #"{"version":"2.0","bin":{"paint":"p.js"}}"#)
    try mac.link("~/Library/pnpm/global/5/node_modules/paint", to: "~/Library/pnpm/global/5/.pnpm/paint@2/node_modules/paint")
    try package("~/.bun/install/global", #"{"dependencies":{"cook":"1"}}"#); try package("~/.bun/install/global/node_modules/cook", #"{"version":"1.2"}"#)
    #expect(mac.all().map { "\($0.installer?.rawValue ?? "") \($0.name)" }.sorted() == ["Bun cook", "npm @shop/kit", "npm inside", "npm old", "npm server", "pnpm paint"], "npm comes with Node")
    let server = try mac.one("server"), kit = try mac.one("@shop/kit")
    #expect(server.commands == ["server", "srv"] && server.about == "A server." && server.version == "14.1" && server.use == .never && server.command == "npm uninstall -g --prefix ~/.npm-global server")
    #expect(kit.commands == ["kit"] && kit.use != .never && kit.command == "npm uninstall -g --prefix ~/.npm-global @shop/kit")
    #expect(try mac.one("inside").command == "npm uninstall -g --prefix ~/.nvm/versions/node/v22.1.0 inside" && mac.one("paint").command == "pnpm remove -g paint" && mac.one("cook").command == "bun remove -g cook")
    #expect(try mac.one("old").command == "npm uninstall -g --prefix /usr/local old")
    let shelf = mac.at("usr/local/lib/node_modules").path
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: shelf)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shelf) }
    #expect(try mac.one("old").command == "sudo npm uninstall -g --prefix /usr/local old", "it belongs to the administrator")
}

@Test func pythonTools() throws {
    let mac = try ToolMac()
    try mac.write("~/.local/share/uv/tools/voice-kit/uv-receipt.toml", #"""
        [tool]
        requirements = [{ name = "voice-kit" }, { name = "extra", url = "https://ada:hunter2@example.com" }]
        entrypoints = [
            { name = "voice", install-path = "/Users/ada/.local/bin/voice", from = "voice-kit" },
        ]
        """#)
    try mac.library("~/.local/share/uv/tools/voice-kit/lib/python3.12/site-packages", "Voice_Kit", "2026.8"); try mac.library("~/.local/share/uv/tools/voice-kit/lib/python3.12/site-packages", "other")
    try mac.program("~/.local/share/uv/tools/voice-kit/bin/voice", ran: 7200); try mac.link("~/.local/bin/voice", to: "~/.local/share/uv/tools/voice-kit/bin/voice")
    try mac.program("~/.local/share/uv/python/cpython-3.12/bin/python3.12"); try mac.link("~/.local/bin/python3.12", to: "~/.local/share/uv/python/cpython-3.12/bin/python3.12")
    try mac.write("~/.local/pipx/venvs/cutout/pipx_metadata.json", #"{"main_package":{"package":"cutout","package_or_url":"https://ada:hunter2@example.com","apps":["cutout"],"package_version":"2.0"}}"#); try mac.program("~/.local/pipx/venvs/cutout/bin/cutout")
    try mac.library("~/Library/Python/3.9/lib/python/site-packages", "pillow"); try mac.library("~/Library/Python/3.9/lib/python/site-packages", "requests"); try mac.library("~/Library/Python/3.9/lib/python/site-packages", "idna", asked: false)
    #expect(mac.all().map(\.name).sorted() == ["Python 3.9 libraries", "cutout", "voice-kit"], "a link to one of them, or to a Python, is not a line")
    let voice = try mac.one("voice-kit"), cutout = try mac.one("cutout")
    #expect(voice.commands == ["voice"] && voice.version == "2026.8" && voice.about == "About Voice_Kit." && voice.use != .never && voice.command == "uv tool uninstall voice-kit")
    #expect(cutout.commands == ["cutout"] && cutout.use == .never && cutout.command == "pipx uninstall cutout")
    var libraries = try mac.one("Python 3.9 libraries")
    #expect(libraries.commands == ["pillow", "requests"] && libraries.others == 1 && libraries.use == .unknown && libraries.command == nil, "no such Python here")
    try mac.write("Library/Developer/CommandLineTools/Library/Frameworks/Python3.framework/Versions/3.9/x"); libraries = try mac.one("Python 3.9 libraries")
    #expect(libraries.command == "/usr/bin/python3 -m pip uninstall pillow requests")
}

@Test func rustAndGo() throws {
    let mac = try ToolMac()
    try mac.write("~/.cargo/.crates2.json", #"{"installs":{"search 14.1.1 (registry+https://github.com/x)":{"bins":["sr"]},"gone 1.0.0 (registry+x)":{"bins":["gone"]}}}"#)
    try mac.program("~/.cargo/bin/sr", ran: 7200); try mac.program("~/.cargo/bin/rustup"); try mac.link("~/.cargo/bin/cargo", to: "~/.cargo/bin/rustup"); try mac.program("~/go/bin/site"); try mac.write("~/.rustup/downloads/x"); try mac.write("~/.rustup/toolchains/stable/x")
    #expect(mac.all().map(\.name) == ["search", "rustup", "site"])
    let search = try mac.one("search"), rustup = try mac.one("rustup"), site = try mac.one("site")
    #expect(search.version == "14.1.1" && search.commands == ["sr"] && search.command == "cargo uninstall search")
    #expect(rustup.commands == ["cargo", "rustup"] && rustup.neededBy == ["search"] && rustup.command == "rustup self uninstall" && rustup.weighed.map(\.lastPathComponent) == ["rustup", "downloads"], "a version of Rust has a line of its own")
    #expect(site.command == nil && site.items.map(\.lastPathComponent) == ["site"], "Go has no way to delete one")
}

@Test func whatNobodyInstalled() throws {
    let mac = try ToolMac()
    try mac.program("~/.local/bin/alone"); try mac.write("~/.local/bin/env"); try mac.link("~/.local/bin/lost", to: "~/Developer/gone"); try mac.program("~/.local/kit/bin/kit"); try mac.link("~/.local/bin/kit", to: "~/.local/kit/bin/kit"); try mac.program("~/.local/bin/mo")
    #expect(mac.all().map(\.name) == ["alone", "kit", "lost", "mo"])
    let alone = try mac.one("alone"), kit = try mac.one("kit"), lost = try mac.one("lost"), mole = try mac.one("mo")
    #expect(alone.maker == nil, "nobody signed it")
    #expect(alone.installer == nil && alone.items.count == 1 && alone.command == nil && alone.use == .never)
    #expect(kit.items.isEmpty && kit.command == nil && kit.parts == [], "only a link: what is behind stays")
    #expect(lost.isGone && lost.items.map(\.lastPathComponent) == ["lost"] && lost.signal() == .gone)
    #expect(mole.neededBy == ["Dustpaw"] && mole.items.isEmpty && mole.command == nil)
}

@Test func anArchiveKeepsAnOldDate() throws {
    let mac = try ToolMac(), now = Date()
    try mac.program("~/.local/bin/packed")
    utimes(mac.at("~/.local/bin/packed").path, [timeval(tv_sec: Int(now.timeIntervalSince1970), tv_usec: 0), timeval(tv_sec: 1_577_836_800, tv_usec: 0)])
    let packed = try mac.one("packed"), installed = try #require(packed.installed)
    #expect(packed.use == .never && abs(installed.timeIntervalSince(now)) < 60, "made in 2020, here since today")
    try mac.program("~/.local/bin/moved", ran: -86400)
    #expect(try mac.one("moved").use == .unknown, "it ran before it came here")
}

@Test func aConnectorNeedsItsProgram() throws {
    let mac = try ToolMac()
    try mac.program("~/.local/bin/calendar")
    let gear = [Gear(kind: .connector, name: "agenda", file: mac.home, readers: [.init(tool: .codex), .init(tool: .antigravity)], start: .here("calendar")), Gear(kind: .connector, name: "other", file: mac.home, readers: [.init(tool: .claude)], start: .here("npx"))]
    let one = try #require(mac.all(gear).first)
    #expect(one.neededBy == ["The connector “agenda”, in Codex and Antigravity"] && one.tools == [.codex, .antigravity])
}

@Test func onlyPlainNamesGoToATerminal() throws {
    for name in ["ffmpeg", "@shop/kit", "python@3.14", "x264", "gtk+3", "a_b.c-d"] { #expect(Programs.command("brew uninstall", [name]) == "brew uninstall \(name)") }
    for name in ["a; rm -rf ~", "$(x)", "`x`", "-rf", "a b", "a\nb", "", "a&b", "é", "~", "a|b"] { #expect(Programs.command("brew uninstall", [name]) == nil, "\(name)") }
    let mac = try ToolMac()
    try mac.write("~/.npm-global/lib/node_modules/a;b/package.json", "{}")
    #expect(try mac.one("a;b").command == nil)
}

@Test func theNotesKeepTheirSecrets() throws {
    let mac = try ToolMac(), key = "hunter2"
    try mac.formula("a", note: #"{"installed_on_request":true,"source":{"path":"https://ada:\#(key)@example.com"}}"#, commands: ["a"])
    try mac.write("~/.npm-global/lib/node_modules/b/package.json", #"{"_resolved":"https://ada:\#(key)@example.com","repository":"\#(key)"}"#)
    try mac.write("~/Library/pnpm/global/5/package.json", #"{"dependencies":{"c":"git+https://ada:\#(key)@example.com"}}"#); try mac.write("~/Library/pnpm/global/5/node_modules/c/package.json", "{}")
    try mac.write("~/.local/share/uv/tools/d/uv-receipt.toml", #"requirements = [{ name = "d", url = "https://ada:\#(key)@example.com" }]"#)
    try mac.write("~/.local/pipx/venvs/e/pipx_metadata.json", #"{"main_package":{"package_or_url":"https://ada:\#(key)@example.com","pip_args":["\#(key)"]}}"#)
    try mac.write("~/.cargo/.crates2.json", #"{"installs":{"f 1.0 (git+https://ada:\#(key)@example.com)":{"bins":["f"]}}}"#); try mac.program("~/.cargo/bin/f")
    try mac.write("~/.npmrc", key); try mac.write("~/.cargo/credentials.toml", key)
    let all = mac.all()
    var everything = ""
    dump(all, to: &everything)
    #expect(all.count == 6 && !everything.contains(key), "whatever is shown comes from here")
}

@Test func onlyOldToolsAreWorthALook() {
    let now = Date(timeIntervalSince1970: 1_766_000_000), file = URL(fileURLWithPath: "/x")
    func signal(_ use: Program.Use, installed days: Double = 200, neededBy: [String] = []) -> Program.Signal? {
        Program(name: "a", installer: .npm, file: file, installed: now - days * 86400, use: use, neededBy: neededBy).signal(now: now)
    }
    #expect(signal(.never, installed: 29) == nil && signal(.never, installed: 31) == .never(now - 31 * 86400) && signal(.unknown) == nil)
    #expect(signal(.last(now - 89 * 86400)) == nil && signal(.last(now - 91 * 86400)) == .unused(now - 91 * 86400))
    #expect(signal(.never, neededBy: ["b"]) == nil && signal(.last(now - 200 * 86400), neededBy: ["b"]) == nil)
}

@Test func theDetailOfACommandLineTool() {
    let home = URL(fileURLWithPath: "/Users/ada"), day = Date(timeIntervalSince1970: 1_766_000_000)
    func values(_ one: Program) -> [String] { one.facts(home: home).map { "\($0.name): \($0.value)" } }
    #expect(values(Program(name: "video", installer: .homebrew, file: URL(fileURLWithPath: "/opt/homebrew/Cellar/video"), version: "8.1", commands: ["a", "b", "c", "d", "e"], installed: day, neededBy: ["subtitles"], others: 2))
        == ["Installed by: Homebrew", "Version: 8.1", "Installed: \(date(day))", "Type: a, b, c and 2 more", "Came along: 2 others", "Needed by: subtitles", "Where: opt › homebrew › Cellar"])
    #expect(values(Program(name: "x", installer: nil, file: home.appending(path: ".local/bin/x"), commands: ["x"])) == ["Installed by: A script or a download", "Type: x", "Where: .local › bin"])
    var signed = Program(name: "x", installer: nil, file: home.appending(path: ".local/bin/x")); signed.maker = "Some Company, Inc."
    #expect(values(signed) == ["Installed by: A script or a download", "Made by: Some Company, Inc.", "Where: .local › bin"] && signed.filter == "By hand")
    #expect(values(Program(name: "Python 3.9 libraries", installer: .pip, file: home.appending(path: "Library/Python/3.9"), commands: ["pillow"]))[1] == "Asked for: pillow")
    var lost = Program(name: "x", installer: nil, file: home)
    #expect(lost.risks.count == 1 && Program(name: "x", installer: .go, file: home).risks.isEmpty)
    lost.isGone = true
    #expect(lost.risks.isEmpty, "only a link leaves")
    #expect([Program.Use.unknown, .never, .last(day)].map(\.order).sorted() == [-.infinity, 0, day.timeIntervalSince1970] && Program.Use.never.words == "Never")
}

@Test func aProjectSaysWhatItDownloadsAgain() throws {
    let mac = try ToolMac(), shop = Repo(folder: mac.at("~/shop")), reader = Repos(home: mac.home)
    try mac.write("~/shop/readme.md")
    #expect(reader.libraries(of: shop) == nil)
    try mac.write("~/shop/node_modules/a/node_modules/b/x.js"); try mac.write("~/shop/apps/web/node_modules/c/x.js")
    let first = try #require(reader.libraries(of: shop))
    #expect(first.back == nil && first.bytes > 0, "nothing says how to get them back")
    try mac.write("~/shop/pnpm-lock.yaml")
    #expect(reader.libraries(of: shop)?.back == ["pnpm install"])
    try mac.write("~/shop/.venv/pyvenv.cfg")
    #expect(reader.libraries(of: shop)?.back == nil, "half of it would be a lie")
    try mac.write("~/shop/uv.lock")
    let both = try #require(reader.libraries(of: shop))
    #expect(both.back == ["pnpm install", "uv sync"] && both.bytes > first.bytes)
    let words = shop.facts(size: 1, libraries: .init(bytes: 612_000_000, back: ["npm install"]), pending: nil, home: mac.home).first { $0.name == "Libraries" }?.value
    #expect(words == "\(bytes(612_000_000)), “npm install” brings them back")
}

@Test func aSignatureNamesTheMaker() {
    #expect(Programs.developer("Developer ID Application: Some Company, Inc. (AB12CD34EF)") == "Some Company, Inc.")
    #expect(Programs.developer("Developer ID Application: One (Two) (AB12CD34EF)") == "One (Two)")
    #expect(["Software Signing", "Developer ID Application: Me", "Apple Development: me (AB12CD34EF)"].compactMap(Programs.developer).isEmpty)
    #expect(Programs.maker(of: URL(fileURLWithPath: "/bin/ls")) == nil && Programs.maker(of: URL(fileURLWithPath: "/no/such/tool")) == nil)
}
