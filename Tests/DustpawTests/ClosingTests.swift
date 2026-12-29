import AppKit
import SwiftUI
import Testing
@testable import Dustpaw

/// Made-up apps: no real one is looked at, nor asked to quit.
final class MadeUpApps: @unchecked Sendable {
    private let lock = NSLock()
    private var there: Set<String> = [], told: [String] = [], posts: [UUID: AsyncStream<Void>.Continuation] = [:]
    /// Those asked to quit, in order. They stay until `close`.
    var asked: [String] { lock.withLock { told } }
    /// How many still wait for news.
    var watchers: Int { lock.withLock { posts.count } }

    func open(_ ids: String...) { lock.withLock { there.formUnion(ids) } }
    /// As macOS does it: gone first, then the news.
    func close(_ ids: String...) { lock.withLock { there.subtract(ids); return Array(posts.values) }.forEach { $0.yield() } }
    /// `patience` is over at once, or never.
    func seen(isPatient: Bool = true) -> OpenApps {
        OpenApps(isOpen: { id in self.lock.withLock { self.there.contains(id) } }, quit: { id in self.lock.withLock { self.told.append(id) } }, changes: {
            AsyncStream { post in
                let id = UUID()
                self.lock.withLock { self.posts[id] = post }
                post.onTermination = { _ in self.lock.withLock { self.posts[id] = nil } }
            }
        }, patience: isPatient ? .seconds(86_400) : .zero)
    }
}

@MainActor private func wait(_ isDone: () -> Bool) async throws {
    for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
    try #require(isDone(), "took more than 10 seconds")
}
private let simulator = Closing.App(name: "Simulator", key: "sim"), xcode = Closing.App(name: "Xcode", key: "xcode")

@MainActor @Test func nothingToCloseNothingToWaitFor() {
    let mac = MadeUpApps()
    #expect(Closing([simulator, xcode], mac.seen()) == nil && Closing([], mac.seen()) == nil)
}

@MainActor @Test func itGoesOnTheMomentTheyAreAllClosed() async throws {
    let mac = MadeUpApps(); mac.open("sim", "xcode", "other")
    let closing = try #require(Closing([simulator, xcode], mac.seen()))
    #expect(closing.title == "Simulator and Xcode are open" && closing.quitTitle == "Quit both")
    var isOver = false
    let work = Task { await closing.wait(); isOver = true }
    closing.quit()
    #expect(mac.asked == ["sim", "xcode"], "asked, and still there")
    #expect(closing.title == "Waiting for Simulator and Xcode…" && closing.isWaiting)
    mac.close("other"); mac.close("sim")
    try await wait { closing.title == "Waiting for Xcode to close…" }
    #expect(!isOver)
    mac.close("xcode")
    await work.value
    #expect(isOver && closing.title == "Waiting for Xcode to close…", "never a sentence without a name")
    try await wait { mac.watchers == 0 }
}

/// Quit from its own menu, or gone before anyone waits.
@MainActor @Test func theButtonIsNotNeeded() async throws {
    let mac = MadeUpApps(); mac.open("xcode")
    let closing = try #require(Closing([simulator, xcode], mac.seen()))
    #expect(closing.title == "Xcode is open" && closing.quitTitle == "Quit Xcode" && !closing.isWaiting)
    mac.close("xcode")
    await closing.wait()
    #expect(mac.asked.isEmpty)
}

@MainActor @Test func anAppThatStaysSaysSoAndIsStillWaitedFor() async throws {
    let mac = MadeUpApps(); mac.open("xcode")
    let closing = try #require(Closing([xcode], mac.seen(isPatient: false))), work = Task { await closing.wait() }
    closing.quit()
    try await wait { closing.title == "Xcode is still open" }
    #expect(!closing.isWaiting && mac.watchers == 1, "it can be asked again")
    closing.quit()
    #expect(mac.asked == ["xcode", "xcode"] && closing.isWaiting)
    mac.close("xcode")
    await work.value
}

/// One that opens meanwhile was not asked to quit.
@MainActor @Test func anotherOneThatOpensIsAskedToo() async throws {
    let mac = MadeUpApps(); mac.open("sim")
    let closing = try #require(Closing([simulator, xcode], mac.seen())), work = Task { await closing.wait() }
    closing.quit(); mac.open("xcode"); mac.close("sim")
    try await wait { closing.title == "Xcode is open" }
    #expect(!closing.isWaiting && mac.asked == ["sim"])
    mac.close("xcode")
    await work.value
}

@MainActor @Test func theMessageKeepsItsSize() async throws {
    let mac = MadeUpApps(); mac.open("sim", "xcode")
    let closing = try #require(Closing([simulator, xcode], mac.seen(isPatient: false))), work = Task { await closing.wait() }
    func size() -> CGSize { NSHostingView(rootView: ClosingView(closing: closing)).fittingSize }
    let asks = size(); closing.quit(); let waits = size()
    try await wait { closing.title == "Simulator and Xcode are still open" }
    let stays = size(); mac.close("sim")
    try await wait { closing.title == "Xcode is still open" }
    for other in [waits, stays, size()] { #expect(asks == other) }
    work.cancel()
}

@Test func eachCardKnowsItsApps() {
    let needed = YourCall.apps.mapValues { $0.map(\.name) }
    #expect(needed == ["Docker data": ["Docker"], "OrbStack data": ["OrbStack"], "Xcode archives": ["Xcode"], "Xcode builds": ["Xcode"], "iPhone simulators": ["Simulator", "Xcode"]])
}
