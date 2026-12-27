import Foundation
import Network
import Testing
@testable import Dustpaw

/// Says what networkQuality says, without going online.
private func program(_ script: String) throws -> String {
    let file = FileManager.default.temporaryDirectory.appending(path: "speed-\(UUID()).sh")
    try "#!/bin/sh\n\(script)\n".write(to: file, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    return file.path
}
private func live(_ down: String, _ bytes: String, _ up: String) -> String {
    #"printf '\033[2K\rDownlink: capacity \#(down), responsiveness 0 RPM (\#(bytes), 4 flows) - Uplink: capacity \#(up), responsiveness 0 RPM (2.000 MB, 1 flow)\r'"#
}
@MainActor private func until(_ isDone: () -> Bool) async {
    for _ in 0..<2000 where !isDone() { try? await Task.sleep(for: .milliseconds(20)) }
}
/// Its 8 seconds can pass before the first line on a busy machine: here, only the program says when it ends.
@MainActor private func patient(_ program: String, _ defaults: UserDefaults = made()) -> SpeedTest { SpeedTest(defaults: defaults, program: program, seconds: 3600) }
private func made() -> UserDefaults { UserDefaults(suiteName: "speed-\(UUID())")! }

@Test func theToolIsReadLiveAndAtTheEnd() {
    let first = SpeedTest.read("Downlink: capacity 175.325 Mbps, responsiveness 594 RPM (88.559 MB, 4 flows) - Uplink: capacity 900.000 Kbps, responsiveness 594 RPM (43.500 MB, 4 flows)")
    #expect(first.down == 175.325 && first.up == 0.9 && first.bytes == 132_059_000)
    let one = SpeedTest.read("Downlink: capacity 1.200 Gbps, responsiveness 0 RPM (900.000 KB, 1 flow) - Uplink: capacity 0.000 Mbps, responsiveness 0 RPM (0 B, 1 flow)")
    #expect(one.down == 1200 && one.up == 0 && one.bytes == 900_000)
    #expect(SpeedTest.read("Uplink capacity: 136.675 Mbps") == .init(up: 136.675) && SpeedTest.read("Download capacity: 88.2 Mbps") == .init(down: 88.2))
    #expect(SpeedTest.read("Idle Latency: 17.594 milliseconds | 3410 RPM") == .init(latency: 17.594) && SpeedTest.read("   Test Endpoint: defra1-edge-bx-006.aaplimg.com") == .init(server: "defra1-edge-bx-006.aaplimg.com"))
    #expect(SpeedTest.read("Uplink Responsiveness: High (48.817 milliseconds | 1229 RPM)") == .init() && SpeedTest.read("Idle Latency:") == .init(), "not the one of a busy line")
    #expect(SpeedTest.read("Responsiveness: Medium (159.876 milliseconds | 375 RPM)") == .init() && SpeedTest.read("   Downlink Phase Length: 7.78s") == .init())
}

@Test func theConnectionIsTheOneMacOSPrefers() {
    #expect(Connection(isOnline: true, types: [.wiredEthernet, .wifi], isExpensive: false) == .ethernet)
    #expect(Connection(isOnline: true, types: [.other, .wifi], isExpensive: false) == .wifi, "through a VPN")
    #expect(Connection(isOnline: true, types: [.wifi], isExpensive: true) == .phone && Connection(isOnline: true, types: [.wiredEthernet], isExpensive: true) == .phone, "with or without its cable")
    #expect(Connection(isOnline: true, types: [.cellular], isExpensive: false) == .phone && Connection(isOnline: true, types: [.other], isExpensive: false) == .other)
    #expect(Connection(isOnline: false, types: [.wifi], isExpensive: false) == .none)
}

/// What it says one way, then the other: networkQuality is asked twice.
private func ways(_ down: String, _ up: String) -> String { "if [ \"$1\" = -u ]; then\n\(down)\nelse\n\(up)\nfi" }

@MainActor @Test func aTestGoesDownThenUpAndIsKeptForItsConnection() async throws {
    let defaults = made(), go = FileManager.default.temporaryDirectory.appending(path: "go-\(UUID())")
    let pause = "while [ ! -f '\(go.path)' ]; do sleep 0.05; done; rm '\(go.path)'"
    let test = patient(try program(ways(
        "\(live("90.000 Mbps", "3.000 MB", "7.000 Mbps"))\n\(pause)\necho 'Test Endpoint: defra1-edge-bx-006.aaplimg.com'\necho 'Downlink capacity: 100.000 Mbps'\necho 'Idle Latency: 17.500 milliseconds | 3410 RPM'",
        "\(live("0.000 Mbps", "0 B", "20.000 Mbps"))\n\(pause)\necho 'Uplink capacity: 25.000 Mbps'\necho 'Idle Latency: 80.000 milliseconds | 700 RPM'")), defaults)
    test.start()
    #expect(!test.isRunning, "offline")
    test.take(.wifi)
    test.start()
    #expect(test.phase == .download && test.shown?.down == 0)
    await until { test.shown?.down == 90 }
    #expect(test.phase == .download && test.shown?.up == 0, "one at a time")
    try Data().write(to: go)
    await until { test.shown?.up == 20 }
    #expect(test.phase == .upload && test.shown?.down == 100, "the first figure stays")
    try Data().write(to: go)
    await until { !test.isRunning }
    #expect(test.shown?.down == 100 && test.shown?.up == 25 && test.note == "tested just now" && !test.hasFailed)
    #expect(test.shown?.latency == 17.5 && test.shown?.place == "Apple, Germany", "before the line was busy")
    test.take(.ethernet)
    #expect(test.shown == nil && test.note == "not tested yet", "the cable has its own")
    let next = SpeedTest(defaults: defaults, program: "/usr/bin/false")
    next.take(.wifi)
    #expect(next.shown?.down == 100 && next.shown?.latency == 17.5, "kept")
}

@MainActor @Test func aResultGetsOlder() throws {
    let defaults = made(), old = SpeedTest.Speed(down: 565, up: 210, date: Date(timeIntervalSinceNow: -12 * 60 - 5))
    defaults.set(try JSONEncoder().encode(["Wi-Fi": old]), forKey: "speed")
    let test = SpeedTest(defaults: defaults, program: "/usr/bin/false")
    test.take(.wifi)
    #expect(test.note == "tested 12m ago")
    // The menu bar has tested since.
    defaults.set(try JSONEncoder().encode(["Wi-Fi": SpeedTest.Speed(down: 40, up: 9)]), forKey: "speed")
    test.reload()
    #expect(test.shown?.down == 40 && test.note == "tested just now")
    test.take(.phone)
    #expect(test.note == "uses up to 100 MB")
}

@MainActor @Test func aPhoneStopsAtItsLimitEachWay() async throws {
    let test = patient(try program(ways(
        "\(live("84.000 Mbps", "40.000 MB", "0.000 Mbps"))\nsleep 0.2\n\(live("85.000 Mbps", "69.000 MB", "0.000 Mbps"))\nsleep 300",
        "\(live("0.000 Mbps", "28.000 MB", "22.000 Mbps"))\nsleep 300")))
    test.take(.phone)
    test.start()
    await until { !test.isRunning }
    #expect(test.shown?.down == 85 && test.shown?.up == 22 && !test.isRunning, "the program had minutes to go")
    #expect(SpeedTest.Phase.allCases.map(\.most).reduce(0, +) == 100e6)
}

@MainActor @Test func aTestStopsWhenItsTimeIsUp() async throws {
    let script = ways("\(live("84.000 Mbps", "3.000 MB", "0.000 Mbps"))\nsleep 300", "\(live("0.000 Mbps", "0 B", "21.000 Mbps"))\nsleep 300")
    let test = SpeedTest(defaults: made(), program: try program(script), seconds: 0)
    test.take(.wifi)
    test.start()
    await until { !test.isRunning }
    #expect(!test.isRunning && test.shown?.down == 84 && test.shown?.up == 21, "with the last figures it had")
}

@MainActor @Test func anOlderMacOSHasNoTimeLimit() async throws {
    let test = patient(try program("if [ \"$3\" = -M ]; then echo 'networkQuality: invalid option -- M'; exit 1; fi\n" + ways("echo 'Downlink capacity: 60.000 Mbps'", "echo 'Uplink capacity: 9.000 Mbps'")))
    test.take(.wifi)
    test.start()
    await until { !test.isRunning }
    #expect(test.shown?.down == 60 && test.shown?.up == 9 && test.shown?.latency == nil && test.shown?.place == "Apple")
}

@Test func theFasterTheMoreItIsGoodFor() {
    func good(_ down: Double, _ up: Double, _ latency: Double? = 20) -> [Tier] { Tier.allCases.filter { $0.missing(.init(down: down, up: up, latency: latency)) == nil } }
    #expect(good(2, 1) == [] && good(5, 5) == [.calls] && good(16, 2) == [.tv], "sending is needed to be seen")
    #expect(good(30, 9) == [.calls, .tv, .gaming, .live] && good(60, 9) == [.calls, .tv, .gaming, .live, .cloud] && good(565, 210) == Tier.allCases)
    #expect(good(565, 210, 90) == [.calls, .tv, .live, .models] && good(565, 210, nil) == Tier.allCases)
    let slow = Tier.cloud.missing(.init(down: 30, up: 9, latency: 90)), far = Tier.cloud.missing(.init(down: 60, up: 9, latency: 90)), quiet = Tier.live.missing(.init(down: 60, up: 2))
    #expect(slow == "↓ 45" && far == "50 ms" && quiet == "↑ 8")
    #expect(Mark.speed(20, .upload) == .good && Mark.speed(5, .upload) == .warning && Mark.speed(4, .upload) == .critical)
}

@MainActor @Test func aStoppedOrFailedTestKeepsTheLastOne() async throws {
    let mark = FileManager.default.temporaryDirectory.appending(path: "alive-\(UUID())")
    let test = patient(try program("\(live("50.000 Mbps", "1.000 MB", "5.000 Mbps"))\necho $$ > '\(mark.path)'\nsleep 300"))
    test.take(.wifi)
    test.start()
    await until { test.shown?.down == 50 }
    await until { FileManager.default.fileExists(atPath: mark.path) }
    test.take(.ethernet)
    #expect(!test.isRunning && test.shown == nil && !test.hasFailed, "two connections would be mixed")
    test.take(.wifi)
    #expect(test.shown == nil)
    let pid = Int32((try? String(contentsOf: mark, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
    await until { kill(pid, 0) != 0 }
    #expect(pid > 0 && kill(pid, 0) != 0, "the tool is really gone")

    let broken = SpeedTest(defaults: made(), program: try program("exit 1"))
    broken.take(.wifi)
    broken.start()
    await until { !broken.isRunning }
    #expect(broken.hasFailed && broken.shown == nil)
}

@Test func theDialGrowsTenfoldPerThird() {
    #expect(Dial.share(0) == 0 && abs(Dial.share(9) - 1.0 / 3) < 0.001 && abs(Dial.share(99) - 2.0 / 3) < 0.001 && Dial.share(999) == 1 && Dial.share(9000) == 1)
}

@Test func theSpeedTestIsAChoice() {
    #expect(Board.standard { _ in true }.places[.speed] == nil && WidgetKind.speed.group == .connections)
}
