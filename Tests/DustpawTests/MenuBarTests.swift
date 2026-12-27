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
    let now = await Vitals.read(since: nil)
    #expect(now.vitals.disk > 1e9 && now.vitals.free > 0 && now.vitals.free < now.vitals.disk)
    #expect(now.vitals.memory > 1e9 && now.vitals.used > 0 && now.vitals.used < now.vitals.memory)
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
