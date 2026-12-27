import SwiftUI
import Testing
@testable import Dustpaw

@Test func whichVersionComesAfter() {
    for (new, own) in [("1.10", "1.9"), ("2.0", "2.0-rc1"), ("1.2.3_1", "1.2.3"), ("v1.3", "1.2"), ("2026.12.1", "2026.9"), ("2024-10-05", "2024-09-30")] { #expect(Newest.isNewer(new, than: own), "\(new) after \(own)") }
    for (new, own) in [("1.9", "1.10"), ("2.0", "2.0"), ("2.0-rc1", "2.0"), ("1.0.0", "1.0"), ("1.2.3", "1.2.3_1")] { #expect(!Newest.isNewer(new, than: own), "\(new) not after \(own)") }
    #expect(Newest.isBig("3.0", from: "2.9") && Newest.isBig("v22", from: "v20.1") && !Newest.isBig("2.10", from: "2.9") && !Newest.isBig("2027.1", from: "2026.12") && !Newest.isBig("x", from: "1"))
}

/// Internet for tests: it writes down each address, and only knows what it was given.
private final class Net: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [String] = []
    var pages: [String: String]
    var isDown = false
    init(_ pages: [String: String] = [:]) { self.pages = pages }
    var asked: [String] { lock.withLock { all } }
    var ask: Updates.Ask { { url in
        self.lock.withLock { self.all.append(url.absoluteString) }
        if self.isDown { throw URLError(.notConnectedToInternet) }
        return self.pages[url.absoluteString].map { Data($0.utf8) }
    } }
}

/// One of each, on a made-up Mac.
private func stocked() throws -> ToolMac {
    let mac = try ToolMac()
    for name in ["jq", "wget", "pinned"] { try mac.formula(name, "1.0", note: "{}") }
    try mac.brew(#"[ "$1" = outdated ] && echo '{"formulae":[{"name":"shop/tap/jq","current_version":"1.1"},{"name":"wget","current_version":"2.0"},{"name":"pinned","current_version":"9","pinned":true}]}'; exit 0"#)
    for name in ["server", "secret"] { try mac.write("~/.npm-global/lib/node_modules/\(name)/package.json", #"{"version":"1.0.0","bin":"x"}"#) }
    try mac.write("~/.npm-global/lib/node_modules/.package-lock.json", #"{"packages":{"node_modules/server":{"resolved":"https://registry.npmjs.org/server"},"node_modules/secret":{"resolved":"git+ssh://git@example.com/secret.git"}}}"#)
    try mac.installer("~/.npm-global/bin/npm", #"echo '"1.4.0"'"#)
    for (name, receipt) in [("black", ""), ("ours", #"requirements = [{ name = "ours", git = "https://example.com/ours" }]"#), ("inner", "[tool.options]\nindex-url = \"https://shop.example.com\"")] {
        try mac.write("~/.local/share/uv/tools/\(name)/uv-receipt.toml", receipt)
        try mac.library("~/.local/share/uv/tools/\(name)/lib/python3.13/site-packages", name, "1.0")
    }
    try mac.write("~/.cargo/.crates2.json", #"{"installs":{"rg 1.0.0 (registry+https://github.com/rust-lang/crates.io-index)":{"bins":["rg"]},"mine 1.0.0 (path+file:///Users/ada/mine)":{"bins":["mine"]}}}"#)
    for name in ["rg", "mine"] { try mac.program("~/.cargo/bin/\(name)") }
    try mac.library("~/Library/Python/3.9/lib/python/site-packages", "pillow"); try mac.library("~/Library/Python/3.9/lib/python/site-packages", "numpy")
    try mac.write("Library/Developer/CommandLineTools/Library/Frameworks/Python3.framework/Versions/3.9")
    try mac.installer("usr/bin/python3", #"echo 'a warning'; echo '[{"name":"pillow","version":"1.0","latest_version":"2.0"},{"name":"came-along","version":"1"}]'"#)
    try mac.program("~/go/bin/site")
    return mac
}
private let pages = ["https://pypi.org/pypi/black/json": #"{"info":{"version":"1.2"}}"#,
                     "https://index.crates.io/2/rg": #"{"vers":"1.0.0","yanked":false}"# + "\n" + #"{"vers":"1.9.0","yanked":false}"# + "\n" + #"{"vers":"1.10.0","yanked":false}"# + "\n" + #"{"vers":"1.11.0","yanked":true}"# + "\n" + #"{"vers":"2.0.0-beta","yanked":false}"#]

@Test func onlyNamesLeaveAndOnlyForWhereTheyComeFrom() async throws {
    let mac = try stocked(), net = Net(pages), programs = mac.all()
    let answers = await Updates(starter: mac.starter, ask: net.ask).all(programs, [], [])
    func answer(_ name: String) throws -> Updates.Answer? { answers[try #require(programs.first { $0.name == name }).key] }
    #expect(net.asked.sorted() == pages.keys.sorted(), "nothing else, and no name of a private one")
    #expect(mac.asked.sorted() == ["brew outdated --json=v2 --formula", "brew update --quiet", "npm view server version --json", "python3 -m pip list --user --outdated --format json --disable-pip-version-check --retries 1"])
    #expect(try answer("jq") == .version("1.1") && answer("wget") == .version("2.0") && answer("pinned") == .version("1.0"), "a pinned one stays")
    #expect(try answer("server") == .version("1.4.0") && answer("black") == .version("1.2") && answer("rg") == .version("1.10.0"), "neither taken back nor a trial")
    #expect(try answer("Python 3.9 libraries") == .version("pillow"), "only what someone asked for")
    for name in ["secret", "ours", "inner", "mine", "site"] { #expect(try answer(name) == .cantTell, "\(name)") }
}

@Test func anAnswerNobodyCanReadIsNotAnAnswer() async throws {
    let mac = try stocked(), net = Net(pages.mapValues { _ in "<html>" })
    try mac.brew("echo nonsense"); try mac.installer("~/.npm-global/bin/npm", #"echo '{"error":{"code":"E404"}}'; exit 1"#); try mac.installer("usr/bin/python3", "echo nonsense")
    let programs = mac.all(), answers = await Updates(starter: mac.starter, ask: net.ask).all(programs, [], [])
    func answer(_ name: String) -> Updates.Answer? { programs.first { $0.name == name }.flatMap { answers[$0.key] } }
    try mac.installer("usr/bin/python3", "echo 'WARNING: Retrying (Retry(total=0' >&2; echo '[]'")
    #expect(await Updates(starter: mac.starter, ask: net.ask).all(programs.filter { $0.installer == .pip }, [], []).values.first == .silent, "offline, pip says that all is well")
    #expect(answer("jq") == .silent && answer("server") == .cantTell && answer("black") == .cantTell && answer("rg") == .cantTell && answer("Python 3.9 libraries") == .silent)
}

@Test func pluginsAndSkillsSayIfTheyAreLate() async throws {
    let mac = try ToolMac(), git = URL(fileURLWithPath: try #require(Repos.git)), net = Net()
    try mac.installer("~/.local/bin/claude")
    for name in ["kit", "plain"] { try mac.write("~/.claude/plugins/cache/shop/\(name)/1/.claude-plugin/plugin.json", "{}") }
    let cache = mac.at("~/.claude/plugins/cache/shop").path
    try mac.write("~/.claude/plugins/installed_plugins.json", #"{"plugins":{"kit@shop":[{"scope":"user","version":"1.0.0","installPath":"\#(cache)/kit/1"}],"plain@shop":[{"scope":"user","version":"3f2a","installPath":"\#(cache)/plain/1"}]}}"#)
    try mac.write("~/.claude/plugins/known_marketplaces.json", #"{"shop":{"installLocation":"\#(mac.at("~/shop").path)"}}"#)
    try mac.write("~/shop/.claude-plugin/marketplace.json", #"{"plugins":[{"name":"kit","source":"./kit","version":"1.1.0"},{"name":"plain","source":"./plain"}]}"#)
    try mac.write("~/shop/kit/.claude-plugin/plugin.json", #"{"version":"1.2.0"}"#)
    try mac.write("~/.claude/skills/shared/SKILL.md", "---\nname: shared\n---\n"); try mac.write("~/.claude/skills/own/SKILL.md", "---\nname: own\n---\n")
    let folder = mac.at("~/.claude/skills/shared").path
    for words in [["init", "-q"], ["remote", "add", "origin", "git@example.com:ada/shared.git"], ["-c", "user.name=ada", "-c", "user.email=ada@example.com", "commit", "-q", "--allow-empty", "-m", "x"]] { #expect(await mac.starter.run(git, ["-C", folder] + words).code == 0) }
    let commit = try #require(await mac.starter.run(git, ["-C", folder, "rev-parse", "HEAD"]).said.first), page = "https://example.com/ada/shared.git/info/refs?service=git-upload-pack"
    let gear = Toolbox(home: mac.home).own().gear
    func answers() async -> [String: Updates.Answer] { let found = await Updates(starter: mac.starter, ask: net.ask).all([], gear, []); return Dictionary(uniqueKeysWithValues: gear.compactMap { one in found[one.key].map { (one.name, $0) } }) }
    net.pages[page] = "001e# service=git-upload-pack\n0000\(commit) HEAD\0thin"
    #expect(await answers() == ["kit": .version("1.2.0"), "plain": .cantTell, "shared": .version(""), "own": .cantTell])
    #expect(mac.asked == ["claude plugin marketplace update"] && net.asked == [page], "without a name or a password")
    net.pages[page] = "0000\(String(repeating: "a", count: 40)) HEAD\0thin"
    #expect(await answers()["shared"] == .version("aaaaaaa"))
}

@Test func appsFromTheAppStoreAndTheOthers() async throws {
    let mac = try ToolMac()
    func app(_ name: String, _ info: String, isBought: Bool = false) throws -> AppItem {
        try mac.write("Applications/\(name).app/Contents/Info.plist", "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>com.example.\(name)</string>\(info)</dict></plist>")
        if isBought { try mac.write("Applications/\(name).app/Contents/_MASReceipt/receipt") }
        return AppItem(path: mac.at("Applications/\(name).app").path, version: "1.0", size: 1, changed: .now, opened: nil, needsPassword: false)
    }
    let apps = [try app("bought", "", isBought: true), try app("fed", "<key>SUFeedURL</key><string>https://example.com/feed.xml</string>"), try app("bare", "<key>SUFeedURL</key><string>http://example.com/open.xml</string>")]
    let store = "https://itunes.apple.com/lookup?entity=macSoftware&country=\(Locale.current.region?.identifier.lowercased() ?? "us")&bundleId=com.example.bought"
    let net = Net([store: #"{"results":[{"version":"1.5","minimumOsVersion":"12.0"}]}"#, "https://example.com/feed.xml": """
        <rss><channel><item><sparkle:version>90</sparkle:version><sparkle:shortVersionString>1.2</sparkle:shortVersionString></item>
        <item><enclosure sparkle:version="100" sparkle:shortVersionString="1.10"/></item>
        <item><sparkle:channel>beta</sparkle:channel><sparkle:shortVersionString>3.0</sparkle:shortVersionString></item>
        <item><sparkle:minimumSystemVersion>99.0</sparkle:minimumSystemVersion><sparkle:shortVersionString>2.0</sparkle:shortVersionString></item></channel></rss>
        """])
    let answers = await Updates(starter: mac.starter, ask: net.ask).all([], [], apps)
    #expect(apps.map { answers[$0.key] } == [.version("1.5"), .version("1.10"), .cantTell], "neither a trial nor one this Mac can’t run")
    #expect(Set(net.asked) == [store, "https://example.com/feed.xml"])
}

@Test func whatGoesTogetherAndWhatDoesNot() throws {
    let mac = try stocked(), programs = mac.all(), now = Date.now
    let latest = ["jq": "1.1", "wget": "2.0", "pinned": "1.0", "server": "1.4.0", "rg": "1.10.0", "Python 3.9 libraries": "pillow", "site": nil]
    let newest = Dictionary(uniqueKeysWithValues: programs.compactMap { one in latest[one.name].map { (one.key, Newest(version: $0, date: now)) } })
    let plan = Installers.late(programs, [], newest, mac.starter)
    #expect(plan.orders.map { "\($0.name) \($0.from!) \($0.to!)" } == ["jq 1.0 1.1", "server 1.0.0 1.4.0"] && plan.big.map(\.name) == ["wget"])
    #expect(plan.big[0].news?.absoluteString == "https://formulae.brew.sh/formula/wget")
    #expect(plan.stays.map(\.name).sorted() == ["Python 3.9 libraries", "rg"])
    func way(_ name: String) throws -> Way { let one = try mac.one(name); return one.update(to: newest[one.key]!.version!, mac.starter) }
    #expect(try way("server") == .run(mac.at("~/.npm-global/bin/npm"), ["install", "-g", "--prefix", mac.at("~/.npm-global").path, "server@latest"]))
    #expect(try way("rg") == .copy("cargo install rg") && way("Python 3.9 libraries") == .copy("/usr/bin/python3 -m pip install --user --upgrade pillow"))
    #expect(try mac.one("jq").update(to: "1.1", mac.starter) == .run(mac.at("opt/homebrew/bin/brew"), ["upgrade", "jq"]))
}

@Test func onlyWhatUpdatesHasAButton() throws {
    let mac = try stocked()
    #expect(try mac.one("jq").canUpdate && mac.one("rg").canUpdate && mac.one("Python 3.9 libraries").canUpdate)
    #expect(try !mac.one("site").canUpdate, "Go keeps no list")
    let file = mac.at("~/x")
    for kind in Gear.Kind.allCases { #expect(!Gear(kind: kind, name: "a", file: file, readers: []).canUpdate, "\(kind)") }
    var plugin = Gear(kind: .plugin, name: "a", file: file, readers: []); plugin.upgrade = "claude plugin update a@shop"
    #expect(plugin.canUpdate)
}

@MainActor @Test func aBigStepIsReadOnceThenGoesWithTheOthers() async throws {
    let mac = try stocked(), (ai, trash, _) = desk(mac, Net()), defaults = UserDefaults(suiteName: "news-\(UUID())")!
    let installers = Installers(ai: ai, trash: trash, defaults: defaults), programs = mac.all(), wget = try mac.one("wget")
    func late(_ version: String) { ai.newest = [wget.key: Newest(version: version, date: .now), programs[0].key: Newest(version: "1.1", date: .now)] }
    late("2.0")
    installers.update(programs, [])
    let first = try #require(installers.plan)
    #expect(first.big.map(\.name) == ["wget"] && !first.orders.contains { $0.name == "wget" })
    installers.join(first.big[0]); installers.join(first.big[0])
    let joined = try #require(installers.plan)
    #expect(joined.big.isEmpty && joined.orders.count { $0.name == "wget" } == 1 && joined.id == first.id && mac.asked.isEmpty, "the same window, and nothing started")
    // Another day, with a small step more.
    late("2.1")
    let later = Installers(ai: ai, trash: trash, defaults: defaults)
    later.update(programs, [])
    #expect(later.plan?.big.isEmpty == true)
    late("3.0")
    later.plan = nil; later.update(programs, [])
    #expect(later.plan?.big.map(\.name) == ["wget"], "another big step")
}

@MainActor private func desk(_ mac: ToolMac, _ net: Net) -> (ai: AIModel, trash: Trash, updates: () -> UpdatesModel) {
    let ai = AIModel(home: mac.home, root: mac.root), files = FilesModel(home: mac.home, places: [], apps: []), trash = Trash(files: files, ai: ai) { $0 }
    return (ai, trash, { UpdatesModel(ai: ai, files: files, trash: trash, file: mac.at("~/kept/updates.json"), ask: net.ask) })
}

@MainActor @Test func nothingLeavesBeforeTheYes() async throws {
    let mac = try stocked(), net = Net(pages), (ai, _, make) = desk(mac, net), updates = make()
    await ai.renew()
    updates.click()
    #expect(updates.isAsking && net.asked.isEmpty && mac.asked.isEmpty && updates.date == nil)
}

/// A check that finds nothing used to say nothing when something was late on another page.
@MainActor @Test func aPageSaysWhenAllOfItIsUpToDate() async throws {
    let mac = try ToolMac(), net = Net(["https://pypi.org/pypi/black/json": #"{"info":{"version":"1.2"}}"#, "https://pypi.org/pypi/ruff/json": #"{"info":{"version":"3.0"}}"#]), (ai, _, make) = desk(mac, net)
    for (name, version) in [("black", "1.0"), ("ruff", "3.0"), ("lost", "1.0")] {
        try mac.write("~/.local/share/uv/tools/\(name)/uv-receipt.toml", ""); try mac.library("~/.local/share/uv/tools/\(name)/lib/python3.13/site-packages", name, version)
    }
    await ai.renew()
    let updates = make(), late = try mac.one("black"), fine = try mac.one("ruff"), unknown = try mac.one("lost")
    #expect(updateWords([late, fine], ai.newest) == nil, "nobody asked yet")
    await updates.check()
    let page = try #require(updateWords([fine], ai.newest)), all = try #require(updateWords([late, fine, unknown], ai.newest))
    #expect(page.text == "Up to date" && page.isFine && page.date == updates.date && updates.isAnswering)
    #expect(all.text == "1 to update" && !all.isFine)
    let none = try #require(updateWords([unknown], ai.newest))
    #expect(none.text == "Can’t tell" && !none.isFine, "a site that does not know it proves nothing")
    net.isDown = true
    await updates.check()
    #expect(!updates.isAnswering, "nobody answered: the note says it")
}

/// Whatever it says, nothing around it moves.
@MainActor @Test func theUpdateButtonNeverChangesItsSize() {
    var widths: [CGFloat] = []
    for isNarrow in [false, true] {
        func size(_ state: UpdateFace.State) -> CGSize {
            NSHostingView(rootView: UpdateFace(state: state, check: {}, act: {}).environment(\.isNarrow, isNarrow)).fittingSize
        }
        let ages: [TimeInterval] = [0, 3540, 82800, 31_449_600], new = size(.new)
        var others: [CGSize] = [size(.late("Update 1…", isChecking: false)), size(.late("See 1280 updates", isChecking: true)), size(.checking(nil))]
        for age in ages {
            let date = Date.now - age
            others += [size(.idle(date)), size(.checking(date)), size(.answer("Up to date", isFine: true, date)), size(.answer("1280 to update", isFine: false, date))]
        }
        #expect(new.height == 34 && others.allSatisfy { $0 == new })
        widths.append(new.width)
    }
    #expect(widths[0] > widths[1] + 30, "a small window leaves its room to the title")
}

@Test func aShortDateSaysTheSame() {
    let now = Date.now, ages: [TimeInterval] = [10, 60, 3540, 3600, 86399, 1_036_800], words = ages.map { briefAgo(now - $0, now: now) }
    #expect(words == ["just now", "1m ago", "59m ago", "1h ago", "23h ago", "12d ago"])
}

@MainActor @Test func offlineTheLastAnswerStays() async throws {
    let mac = try ToolMac(), net = Net(["https://pypi.org/pypi/black/json": #"{"info":{"version":"1.2"}}"#]), (ai, trash, make) = desk(mac, net)
    try mac.write("~/.local/share/uv/tools/black/uv-receipt.toml", ""); try mac.library("~/.local/share/uv/tools/black/lib/python3.13/site-packages", "black", "1.0")
    await ai.renew()
    let updates = make(), black = try mac.one("black")
    await updates.check()
    let date = try #require(updates.date)
    #expect(black.newer(ai.newest) == "1.2" && ai.blocks?.updates == 1)
    net.isDown = true
    await updates.check()
    #expect(updates.date == date && black.newer(ai.newest) == "1.2" && trash.note?.text == "Nobody answered. Is this Mac online?")
    ai.newest = ["/Applications/Notes.app": Newest(version: "2", date: date)]
    net.isDown = false
    await updates.check()
    #expect(ai.newest.count == 2, "what was not read yet keeps its answer")
    ai.newest = [:]
    #expect(make().date == updates.date && black.newer(ai.newest) == "1.2", "kept for the next time")
    try FileManager.default.removeItem(at: mac.at("~/.local/share/uv/tools/black/lib")); try mac.library("~/.local/share/uv/tools/black/lib/python3.13/site-packages", "black", "1.2")
    #expect(try mac.one("black").newer(ai.newest) == nil, "updated from a terminal since")
}

@MainActor @Test func anUpdateIsReadAgainFromTheDisk() async throws {
    let mac = try ToolMac(), (ai, trash, _) = desk(mac, Net()), installers = Installers(ai: ai, trash: trash)
    for name in ["jq", "tree"] { try mac.formula(name, "1.0", note: "{}") }
    try mac.brew(#"[ $2 = jq ] && mv "$(dirname "$0")/../Cellar/jq/1.0" "$(dirname "$0")/../Cellar/jq/1.1"; exit 0"#)
    let programs = mac.all()
    await ai.renew()
    ai.newest = Dictionary(uniqueKeysWithValues: programs.map { ($0.key, Newest(version: "1.1", date: .now)) })
    installers.update(programs, [])
    await installers.go(try #require(installers.plan))
    let ids = programs.map(\.id)
    #expect(mac.asked == ["brew upgrade jq", "brew upgrade tree"] && installers.steps[ids[0]] == .done && installers.steps[ids[1]] == .failed("Homebrew says it is done, but it is still version 1.0."))
    #expect(ai.programs?.map(\.version) == ["1.1", "1.0"] && ai.blocks?.updates == 1, "the page follows")
}
