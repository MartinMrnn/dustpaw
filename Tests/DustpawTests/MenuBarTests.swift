import Foundation
import Testing
@testable import Dustpaw

@Test func theBatterySaysWhatIsLeft() {
    func line(_ percent: Double, _ isPlugged: Bool, _ isCharging: Bool, _ minutes: Int?) -> String { Vitals.Power(percent: percent, isPlugged: isPlugged, isCharging: isCharging, minutes: minutes).line }
    #expect(line(78, false, false, 402) == "6h 42m left" && line(9, false, false, 25) == "25m left" && line(78, false, false, nil) == "On battery")
    #expect(line(78, true, true, 48) == "Full in 48m" && line(20, true, true, 120) == "Full in 2h 0m" && line(78, true, true, nil) == "Charging")
    #expect(line(100, true, false, nil) == "On power, full" && line(80, true, false, nil) == "On power", "macOS can stop at 80%")
}

@Test func powerIsReadFromMacOS() {
    #expect(Vitals.power(["Type": "InternalBattery", "Power Source State": "Battery Power", "Current Capacity": 39, "Max Capacity": 50, "Is Charging": false, "Time to Empty": 402, "Time to Full Charge": 0]) == .init(percent: 78, isPlugged: false, isCharging: false, minutes: 402))
    #expect(Vitals.power(["Type": "InternalBattery", "Power Source State": "AC Power", "Current Capacity": 91, "Max Capacity": 100, "Is Charging": true, "Time to Empty": 0, "Time to Full Charge": -1]) == .init(percent: 91, isPlugged: true, isCharging: true, minutes: nil), "still counting")
    #expect(Vitals.power(["Type": "UPS", "Current Capacity": 100, "Max Capacity": 100]) == nil)
}

@Test func theProcessorIsBusyBetweenTwoReadings() {
    #expect(Vitals.Ticks(busy: 150, all: 1200).busy(since: .init(busy: 100, all: 1000)) == 25)
    #expect(Vitals.Ticks(busy: 100, all: 1000).busy(since: .init(busy: 100, all: 1000)) == nil && Vitals.Ticks(busy: 5, all: 10).busy(since: .init(busy: 100, all: 1000)) == nil, "the counters start again one day")
}

@Test func thisMacCanBeRead() async {
    let now = await Vitals.read(for: [.storage, .memory, .network], since: nil)
    #expect(now.vitals.disk > 1e9 && now.vitals.free > 0 && now.vitals.free < now.vitals.disk)
    #expect(now.vitals.memory > 1e9 && now.vitals.used > 0 && now.vitals.used < now.vitals.memory)
    #expect(now.vitals.traffic == nil && now.vitals.heat == nil, "it takes two readings, and nobody asked for the heat")
    let none = await Vitals.read(for: [], since: now.counts)
    #expect(none.vitals.disk == 0 && none.vitals.used == 0 && none.vitals.busy == nil && none.vitals.traffic == nil)
}

@Test func theNetworkIsCountedBetweenTwoReadings() {
    let start = ContinuousClock.now
    func counts(_ seconds: Double, _ cables: [String: Vitals.Bytes]) -> Vitals.Counts { .init(date: start + .seconds(seconds), bytes: cables) }
    let old = counts(0, ["en0": .init(down: 1000, up: 500), "en5": .init(down: 4_000_000_000, up: 10)])
    #expect(counts(2, ["en0": .init(down: 5000, up: 700), "en5": .init(down: 4_000_002_000, up: 10)]).traffic(since: old) == .init(down: 3000, up: 100))
    // A counter that starts again, and a cable that was not there: silence, never a huge speed.
    #expect(counts(2, ["en0": .init(down: 10, up: 900), "en5": .init(down: 7, up: 10), "en7": .init(down: 900_000, up: 900_000)]).traffic(since: old) == .init(down: 0, up: 200))
    #expect(counts(0, [:]).traffic(since: old) == nil && counts(2, [:]).traffic(since: old) == nil, "offline")
}

@Test func theFirstDeviceToRunOutComesFirst() {
    let said = #"""
    {"SPBluetoothDataType":[{"controller_properties":{"controller_state":"attrib_on"},
      "device_connected":[{"Desk mouse":{"device_batteryLevelMain":"64%","device_minorType":"Mouse"}},
        {"Buds":{"device_batteryLevelCase":"3%","device_batteryLevelLeft":"40 %","device_batteryLevelRight":"18%","device_minorType":"Headphones"}},
        {"Speaker":{"device_minorType":"Speaker"}}],
      "device_not_connected":[{"Old mouse":{"device_batteryLevelMain":"1%"}}]}]}
    """#
    #expect(Vitals.devices(Data(said.utf8)) == [.init(name: "Buds", kind: "Headphones", percent: 18), .init(name: "Desk mouse", kind: "Mouse", percent: 64)], "a case is not what stops the music")
    for nothing in ["", "{}", #"{"SPBluetoothDataType":[{}]}"#] { #expect(Vitals.devices(Data(nothing.utf8)).isEmpty) }
}

@Test func aSlowAnswerIsNotWaitedFor() async {
    // Not timed: on a busy Mac, 50 milliseconds can take half a minute.
    await confirmation("it was stopped") { stopped in
        let late = await Vitals.within(.milliseconds(50)) { () -> Int? in
            if (try? await Task.sleep(for: .seconds(300))) == nil { stopped() }
            return 1
        }
        #expect(late == nil)
    }
    let soon = await Vitals.within(.seconds(300)) { 1 }
    #expect(soon == 1)
}

@Test func theAppsAddUpToTheProcessor() {
    func app(_ name: String, _ time: Double) -> Sensors.App { .init(name: name, bytes: 0, path: nil, time: time) }
    let old = [app("Video", 100), app("Web", 50), app("Gone", 9)], now = [app("Video", 108), app("Web", 51), app("New", 0.4), app("Quiet", 3)]
    // Two seconds of eight cores.
    let loads = Sensors.loads(now, since: old, seconds: 2, cores: 8, busy: 62.5)
    #expect(loads.map(\.app.name) == ["Video", "Web", "macOS"], "a new one had no first reading")
    #expect(loads.map(\.percent) == [50, 6.25, 6.25])
    #expect(Sensors.loads(now, since: old, seconds: 2, cores: 8, busy: 40).map(\.app.name) == ["Video", "Web"], "never less than nothing")
    #expect(Sensors.loads(now, since: old, seconds: 0, cores: 8, busy: 40).isEmpty)
}

@Test func thisProgramUsesTheProcessor() async throws {
    // Its own time, not the one of the clock: on a busy Mac, others take most of that one.
    func used() -> UInt64 { clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) }
    let old = Sensors.read([.appMemory]).apps, start = used()
    var x = 1.0
    while used() - start < 400_000_000 { x = sin(x) + 1 }
    let loads = Sensors.loads(Sensors.read([.appMemory]).apps, since: old, seconds: 0.4, cores: 1, busy: nil)
    // In seconds, and not in the units of the chip: 40 times less.
    #expect(x > 0 && (loads.first?.percent ?? 0) > 50)
}

@Test func theHealthOfTheBatteryIsTheOneOfMacOS() {
    let said = #"{"SPPowerDataType":[{"_name":"spbattery_information","sppower_battery_health_info":{"sppower_battery_cycle_count":112,"sppower_battery_health":"Good","sppower_battery_health_maximum_capacity":"96 %"}},{"_name":"other"}]}"#
    #expect(Vitals.capacity(Data(said.utf8)) == 96 && Vitals.capacity(Data()) == nil)
}

@Test func onlyADiskThatCanLeaveIsListed() {
    #expect(Vitals.canLeave(isRoot: false, isInternal: false, isEjectable: false) && Vitals.canLeave(isRoot: false, isInternal: nil, isEjectable: true))
    #expect(!Vitals.canLeave(isRoot: true, isInternal: true, isEjectable: false) && !Vitals.canLeave(isRoot: false, isInternal: true, isEjectable: false))
    #expect(!Vitals.canLeave(isRoot: true, isInternal: false, isEjectable: true), "a Mac that starts from an external disk")
}

/// What launchctl was asked, and nothing done.
private actor Asked {
    var all: [[String]] = []
    let refuses: String?
    init(refuses: String? = nil) { self.refuses = refuses }
    func take(_ words: [String]) -> Bool { all.append(words); return words.first != refuses }
}
@MainActor private struct Desk {
    let folder = FileManager.default.temporaryDirectory.appending(path: "agents-\(UUID())/LaunchAgents"), asked: Asked
    init(refuses: String? = nil) { asked = Asked(refuses: refuses) }
    var file: URL { folder.appending(path: "local.dustpaw.menu.plist") }
    var written: [String: Any]? { (try? Data(contentsOf: file)).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } }
    func keeper(_ app: String = "/Apps/Dustpaw.app", build: String = "one") -> Keeper { let asked = asked; return Keeper(app: URL(fileURLWithPath: app), build: build, folder: folder) { await asked.take($0) } }
}

@MainActor @Test func theMenuBarIsKeptUntilItIsRemoved() async {
    let desk = Desk(), keeper = desk.keeper()
    #expect(!keeper.isOn && desk.written == nil, "nothing without a yes")
    await keeper.refresh(); #expect(desk.written == nil)
    await keeper.turn(on: true)
    #expect(keeper.isOn && desk.written?["ProgramArguments"] as? [String] == ["/Apps/Dustpaw.app/Contents/Helpers/DustpawMenu.app/Contents/MacOS/DustpawMenu"] && desk.written?["RunAtLoad"] as? Bool == true)
    let first = await desk.asked.all.map { $0[0] }
    #expect(first == ["bootout", "bootstrap"])
    // The next launch: it is there already.
    let next = desk.keeper(); await next.refresh()
    let second = await desk.asked.all.count
    #expect(next.isOn && second == 2)
    // An update: the old one is still running.
    let update = desk.keeper(build: "two"); await update.refresh()
    let third = await desk.asked.all.count
    #expect(third == 4)
    await update.turn(on: false)
    let last = await desk.asked.all.last?.first
    #expect(!update.isOn && desk.written == nil && last == "bootout")
}

@MainActor @Test func homebrewMovesEachVersion() async {
    let desk = Desk(); await desk.keeper("/opt/homebrew/Cellar/dustpaw/1.12.0/Dustpaw.app").turn(on: true)
    #expect((desk.written?["ProgramArguments"] as? [String])?.first?.hasPrefix("/opt/homebrew/opt/dustpaw/Dustpaw.app/") == true)
}

@MainActor @Test func aRefusalIsSaid() async {
    let desk = Desk(refuses: "bootstrap"), keeper = desk.keeper()
    await keeper.turn(on: true)
    #expect(!keeper.isOn && keeper.failure != nil && desk.written == nil, "nothing is left behind")
}

@Test func aFigureTurnsAmberThenRed() throws {
    #expect(Mark.disk(79, free: 90e9) == nil && Mark.disk(85, free: 37e9) == .warning && Mark.disk(95, free: 25e9) == .critical)
    #expect(Mark.disk(95, free: 100e9) == .warning, "a big disk still has room")
    #expect(Mark.battery(21, isPlugged: false) == nil && Mark.battery(20, isPlugged: false) == .warning && Mark.battery(10, isPlugged: false) == .critical && Mark.battery(5, isPlugged: true) == nil)
    #expect(Mark.heat(84) == nil && Mark.heat(85) == .warning && Mark.heat(100) == .critical)
    #expect(Mark.speed(0) == .critical && Mark.speed(10) == .warning && Mark.speed(49.9) == .warning && Mark.speed(50) == .good)
    #expect(Vitals.pressure(1) == nil && Vitals.pressure(2) == .warning && Vitals.pressure(4) == .critical)

    // Overview says the same, with a word.
    func issues(_ percent: Int, _ status: String) throws -> [Dustpaw.Issue] {
        try Dustpaw.Issue.all(in: Snapshot.decode(#"{"hardware":{"model":"Mac","cpu_model":"Apple M4"},"health_score":90,"cpu":{"usage":3,"load1":1,"logical_cpu":8},"memory":{"used":1,"total":2,"used_percent":50,"swap_used":0,"pressure":"normal"},"batteries":[{"percent":\#(percent),"status":"\#(status)","time_left":"","capacity":96}]}"#))
    }
    let low = try issues(18, "discharging"), empty = try issues(8, "discharging"), plugged = try issues(8, "charging")
    #expect(low.map(\.word) == ["low"] && low.first?.level == .warning && empty.map(\.word) == ["almost empty"] && empty.first?.level == .critical && plugged.isEmpty)
}
