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
    #expect(SpeedTest.read("Responsiveness: Medium (159.876 milliseconds | 375 RPM)") == .init() && SpeedTest.read("   Downlink Phase Length: 7.78s") == .init())
}

@Test func theConnectionIsTheOneMacOSPrefers() {
    #expect(Connection(isOnline: true, types: [.wiredEthernet, .wifi], isExpensive: false) == .ethernet)
    #expect(Connection(isOnline: true, types: [.other, .wifi], isExpensive: false) == .wifi, "through a VPN")
    #expect(Connection(isOnline: true, types: [.wifi], isExpensive: true) == .phone && Connection(isOnline: true, types: [.wiredEthernet], isExpensive: true) == .phone, "with or without its cable")
    #expect(Connection(isOnline: true, types: [.cellular], isExpensive: false) == .phone && Connection(isOnline: true, types: [.other], isExpensive: false) == .other)
    #expect(Connection(isOnline: false, types: [.wifi], isExpensive: false) == .none)
}

@MainActor @Test func aTestIsLiveThenKeptForItsConnection() async throws {
    let defaults = made(), go = FileManager.default.temporaryDirectory.appending(path: "go-\(UUID())")
    let test = patient(try program("\(live("90.000 Mbps", "3.000 MB", "20.000 Mbps"))\nwhile [ ! -f '\(go.path)' ]; do sleep 0.05; done\necho 'Uplink capacity: 25.000 Mbps'\necho 'Downlink capacity: 100.000 Mbps'"), defaults)
    test.start()
    #expect(!test.isRunning, "offline")
    test.take(.wifi)
    test.start()
    #expect(test.isRunning && test.shown?.down == 0)
    await until { test.shown?.down == 90 }
    #expect(test.isRunning && test.shown?.up == 20)
    try Data().write(to: go)
    await until { !test.isRunning }
    #expect(test.shown?.down == 100 && test.shown?.up == 25 && test.isNew && !test.hasFailed)
    test.take(.ethernet)
    #expect(test.shown == nil && !test.isNew, "the cable has its own")
    let next = SpeedTest(defaults: defaults, program: "/usr/bin/false")
    next.take(.wifi)
    #expect(next.shown?.down == 100 && !next.isNew, "kept")
}

@MainActor @Test func aPhoneStopsAtItsLimit() async throws {
    let script = "\(live("84.000 Mbps", "60.000 MB", "21.000 Mbps"))\nsleep 0.2\n\(live("85.000 Mbps", "99.000 MB", "22.000 Mbps"))\nsleep 300"
    let test = patient(try program(script))
    test.take(.phone)
    test.start()
    await until { !test.isRunning }
    #expect(test.shown?.down == 85 && test.shown?.up == 22 && !test.isRunning, "the program had minutes to go")
}

@MainActor @Test func aTestStopsWhenItsTimeIsUp() async throws {
    let script = "\(live("84.000 Mbps", "3.000 MB", "21.000 Mbps"))\nsleep 300"
    let test = SpeedTest(defaults: made(), program: try program(script), seconds: 0)
    test.take(.wifi)
    test.start()
    await until { !test.isRunning }
    #expect(!test.isRunning && test.shown?.down == 84 && test.isNew, "with the last figure it had")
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
