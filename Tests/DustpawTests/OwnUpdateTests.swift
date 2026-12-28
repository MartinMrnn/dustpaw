import Foundation
import Testing
@testable import Dustpaw

/// GitHub for tests: it counts the questions, and gives one answer.
private final class GitHub: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [String] = []
    var answer: Result<String?, URLError>
    init(_ tag: String) { answer = .success(#"{"tag_name":"\#(tag)","html_url":"https://example.com/elsewhere"}"#) }
    var asked: [String] { lock.withLock { all } }
    var ask: Updates.Ask { { url in
        self.lock.withLock { self.all.append(url.absoluteString) }
        return try self.answer.get().map { Data($0.utf8) }
    } }
}

@MainActor private final class Desk {
    let mac: ToolMac, net: GitHub, defaults = UserDefaults(suiteName: "test-\(UUID())")!
    var opened: [String] = [], isBusy = false, canOpen = true
    init(_ tag: String = "v1.15.0") throws { (mac, net) = (try ToolMac(), GitHub(tag)) }

    /// Puts Dustpaw there, in that version.
    func put(_ app: String, _ version: String) throws { try mac.write(app + "/Contents/Info.plist", Self.info(version)) }
    static func info(_ version: String) -> String { #"<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleShortVersionString</key><string>\#(version)</string></dict></plist>"# }
    func own(_ app: String, version: String = "1.14.0") -> OwnUpdate {
        OwnUpdate(app: mac.at(app), version: version, starter: mac.starter, defaults: defaults, least: .zero, ask: net.ask, isBusy: { self.isBusy }, open: { self.opened.append($0.path); return self.canOpen })
    }
}
private let brewed = "opt/homebrew/Cellar/dustpaw/1.14.0/Dustpaw.app", linked = "opt/homebrew/opt/dustpaw/Dustpaw.app", scripted = "~/Applications/Dustpaw.app"

@MainActor @Test func onlyAVersionNumberIsRead() async throws {
    for (tag, isOut) in [("v1.15.0", true), ("v1.14.1", true), ("v2.0.0", true), ("v1.14.0", false), ("v1.9.0", false), ("v1.13.9", false)] {
        let desk = try Desk(tag), own = desk.own(scripted)
        await own.look()
        #expect((own.next != nil) == isOut && own.state == .still, "\(tag)")
        #expect(desk.net.asked == ["https://api.github.com/repos/MartinMrnn/dustpaw/releases/latest"])
    }
    for answer in ["<html>", "{}", "[]", #"{"tag_name":15}"#, #"{"tag_name":"v1.15.0; rm -rf ~"}"#, #"{"tag_name":"v1.15.0/../../other"}"#, #"{"tag_name":"v1.15"}"#, #"{"tag_name":"v1.15.0-rc1"}"#, #"{"tag_name":"v99999999999999999999.0.0"}"#] {
        let desk = try Desk(), own = desk.own(scripted)
        desk.net.answer = .success(answer)
        await own.look()
        #expect(own.next == nil && own.failure != nil, "\(answer)")
    }
}

@MainActor @Test func withoutAnAnswerTheLastOneStays() async throws {
    let desk = try Desk(), own = desk.own(scripted)
    await own.look()
    // Refused, then offline.
    for answer in [Result<String?, URLError>.success(nil), .failure(URLError(.notConnectedToInternet))] {
        desk.net.answer = answer
        await own.look()
        #expect(own.next == "1.15.0" && own.failure == "No answer from GitHub")
    }
    #expect(desk.own(scripted).next == "1.15.0", "the next day too")
    #expect(desk.own(scripted, version: "1.15.0").next == nil, "once it is installed, by any way")
}

@MainActor @Test func onceADayAndNoMore() async throws {
    let desk = try Desk("v1.14.0"), own = desk.own(scripted), now = Date.now
    await own.lookOnceADay(now)
    await own.lookOnceADay(now + 3600)
    await desk.own(scripted).lookOnceADay(now + 86000)
    #expect(desk.net.asked.count == 1, "opened again, it is the same day")
    // A refused question is a question. Nobody clicked: nothing to say.
    desk.net.answer = .success(nil)
    await own.lookOnceADay(now + 86500)
    await own.lookOnceADay(now + 86600)
    #expect(desk.net.asked.count == 2 && own.failure == nil)
    // Offline, nothing left: it asks once this Mac is online.
    desk.net.answer = .failure(URLError(.notConnectedToInternet))
    await own.lookOnceADay(now + 200_000)
    desk.net.answer = .success(#"{"tag_name":"v1.15.0"}"#)
    await own.lookOnceADay(now + 200_060)
    #expect(own.next == "1.15.0" && own.failure == nil)
}

/// What a request says without being asked: the version of macOS, and the languages of its user.
@Test func aRequestSaysNothingOfThisMac() {
    let words = Updates.settings.httpAdditionalHeaders as? [String: String]
    #expect(words == ["User-Agent": "Dustpaw", "Accept-Language": "en"] && !Updates.settings.httpShouldSetCookies)
}

@MainActor @Test func homebrewUpdatesItsOwn() async throws {
    let desk = try Desk()
    try desk.put(brewed, "1.14.0")
    try desk.mac.link("opt/homebrew/opt/dustpaw", to: "opt/homebrew/Cellar/dustpaw/1.14.0")
    let next = desk.mac.at("opt/homebrew/Cellar/dustpaw/1.15.0/Dustpaw.app/Contents"), link = desk.mac.at("opt/homebrew/opt/dustpaw").path
    try desk.mac.brew("[ \"$1\" = upgrade ] && mkdir -p '\(next.path)' && echo '\(Desk.info("1.15.0"))' > '\(next.path)/Info.plist' && ln -sfn '\(next.path)/../..' '\(link)'; exit 0")
    // As it is opened from the Applications folder.
    try desk.mac.link("Applications/Dustpaw.app", to: linked)
    let own = desk.own("Applications/Dustpaw.app")
    #expect(own.canInstall)
    await own.look(); await own.install()
    #expect(desk.mac.asked == ["brew update --quiet", "brew upgrade --formula dustpaw"])
    #expect(desk.opened == [desk.mac.at(linked).path], "the link, not the folder of a version")
}

@MainActor @Test func theScriptUpdatesItsOwn() async throws {
    let desk = try Desk()
    try desk.put(scripted, "1.14.0")
    try desk.mac.installer("bin/bash", "echo '\(Desk.info("1.15.0"))' > '\(desk.mac.at(scripted).path)/Contents/Info.plist'")
    let own = desk.own(scripted)
    await own.look(); await own.install()
    let asked = try #require(desk.mac.asked.first)
    #expect(desk.mac.asked.count == 1 && asked.hasSuffix("https://raw.githubusercontent.com/MartinMrnn/dustpaw/main/install.sh | /bin/bash"))
    #expect(asked.contains("pipefail") && asked.contains("--proto =https"))
    #expect(desk.opened == [desk.mac.at(scripted).path])
}

/// The old one is still there, and Dustpaw says why it is not the new one.
@MainActor @Test func aFailedInstallOpensNothing() async throws {
    let desk = try Desk()
    try desk.put(scripted, "1.14.0")
    let own = desk.own(scripted)
    await own.look()
    try desk.mac.installer("bin/bash", "echo 'The download is damaged, and nothing was changed. Try again.'; exit 1")
    await own.install()
    #expect(own.failure == "The download is damaged, and nothing was changed. Try again." && own.next == "1.15.0")
    // What an installer says is not a proof.
    try desk.mac.installer("bin/bash", "exit 0")
    await own.install()
    #expect(own.failure?.contains("still version 1.14.0") == true && desk.opened.isEmpty)
    // Installed, but macOS does not open it.
    try desk.mac.installer("bin/bash", "echo '\(Desk.info("1.15.0"))' > '\(desk.mac.at(scripted).path)/Contents/Info.plist'")
    desk.canOpen = false
    await own.install()
    #expect(own.failure == "Installed. Quit Dustpaw and open it again.")
}

@MainActor @Test func nothingIsReplacedDuringSomethingElse() async throws {
    let desk = try Desk()
    try desk.put(scripted, "1.14.0")
    try desk.mac.installer("bin/bash", "exit 0")
    let own = desk.own(scripted)
    await own.install()
    #expect(desk.mac.asked.isEmpty, "nothing to install yet")
    await own.look()
    desk.isBusy = true
    await own.install()
    #expect(desk.mac.asked.isEmpty && own.state == .still)
}

/// Someone who quits during the installation wants it closed.
@MainActor @Test func quittingWaitsAndDoesNotOpenAgain() async throws {
    let desk = try Desk()
    try desk.put(scripted, "1.14.0")
    try desk.mac.installer("bin/bash", "sleep 0.3; echo '\(Desk.info("1.15.0"))' > '\(desk.mac.at(scripted).path)/Contents/Info.plist'")
    let own = desk.own(scripted)
    await own.look()
    let work = Task { await own.install() }
    while own.state != .installing { await Task.yield() }
    own.leave()
    await work.value
    #expect(own.state == .still && desk.opened.isEmpty)
}

/// Built by hand, or put there by an administrator: Dustpaw shows where the new one is, and touches nothing.
@MainActor @Test func elsewhereItOnlySaysSo() async throws {
    for app in ["Applications/Dustpaw.app", "~/code/dustpaw/Dustpaw.app", "opt/homebrew/Cellar/other/1.0/Dustpaw.app"] {
        let desk = try Desk()
        try desk.put(app, "1.14.0")
        try desk.mac.installer("bin/bash", "exit 0"); try desk.mac.brew("exit 0")
        let own = desk.own(app)
        await own.look(); await own.install()
        #expect(own.next == "1.15.0" && !own.canInstall && desk.mac.asked.isEmpty, "\(app)")
        #expect(own.news?.absoluteString == "https://github.com/MartinMrnn/dustpaw/releases/tag/v1.15.0")
    }
}
