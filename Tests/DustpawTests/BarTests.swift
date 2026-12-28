import Foundation
import Testing
@testable import Dustpaw

/// Every way to choose up to five widgets, in every order, and a few whole ones.
private let many: [Bar] = {
    var all: [[BarWidget]] = [[]], last = all
    for _ in 0..<4 {
        last = last.flatMap { bar in BarWidget.allCases.filter { !bar.contains($0) }.map { bar + [$0] } }
        all += last
    }
    return (all + [BarWidget.allCases, BarWidget.allCases.reversed()]).map(Bar.init)
}()
private func middle(_ frame: CGRect) -> CGPoint { CGPoint(x: frame.midX, y: frame.midY) }

@Test func theFirstPanelIsTheOneOfBefore() {
    let bar = Bar.standard, frames = bar.frames
    #expect(bar.widgets == [.speed, .storage, .memory, .processor, .battery])
    #expect(frames[.speed] == CGRect(x: 0, y: 0, width: 292, height: 234))
    #expect(frames[.storage] == CGRect(x: 0, y: 246, width: 141, height: 90) && frames[.memory] == CGRect(x: 151, y: 246, width: 141, height: 90))
    #expect(frames[.processor] == CGRect(x: 0, y: 346, width: 141, height: 90) && frames[.battery] == CGRect(x: 151, y: 346, width: 141, height: 90))
    #expect(bar.awake == 446 && bar.height == 486, "the row that keeps the Mac awake is under all of them")
}

@Test func thePanelNeverHasAHole() {
    for bar in many {
        let frames = bar.frames, rows = Dictionary(grouping: bar.widgets) { frames[$0]!.minY }
        var bottom = 0.0
        for (top, row) in rows.sorted(by: { $0.key < $1.key }) {
            let wide = row.reduce(0) { $0 + Double(frames[$1]!.width) } + 10 * Double(row.count - 1), heights = Set(row.map { frames[$0]!.height })
            #expect(wide == Bar.width && heights.count == 1 && Double(top) - bottom <= 12, "\(bar.widgets)")
            bottom = Double(frames[row[0]]!.maxY)
        }
        #expect(bar.awake - bottom <= 12 && bar.height == bar.awake + 40)
    }
}

@Test func aWidgetLandsWhereItIsDropped() {
    for bar in many { for widget in bar.widgets {
        // From its own place nothing moves. From the library, it goes there without parting a pair.
        let place = bar.frames[widget]!, new = bar.removing(widget).dropping(widget, at: middle(place))
        #expect(bar.dropping(widget, at: middle(place)) == bar, "\(widget) in \(bar.widgets)")
        #expect(new.frames[widget]!.minY == place.minY && new.height <= bar.height, "\(widget) in \(bar.widgets)")
    } }
    #expect(Bar.standard.dropping(.wipe, at: CGPoint(x: 146, y: 5000)).widgets.last == .wipe && Bar(widgets: []).dropping(.wipe, at: .zero).widgets == [.wipe])
}

@Test func theArrowsMoveAWidget() {
    let bar = Bar.standard
    #expect(bar.moving(.memory, by: -1)?.widgets == [.speed, .memory, .storage, .processor, .battery])
    #expect(bar.moving(.speed, by: -1) == nil && bar.moving(.battery, by: 1) == nil && bar.moving(.wipe, by: 1) == nil)
    // To the row above or under, in one go.
    #expect(bar.moving(.battery, rows: -1)?.widgets == [.speed, .storage, .battery, .memory, .processor])
    #expect(bar.moving(.storage, rows: -1)?.widgets == [.storage, .speed, .memory, .processor, .battery])
    #expect(bar.moving(.speed, rows: 1)?.widgets == [.storage, .speed, .memory, .processor, .battery])
    #expect(bar.moving(.speed, rows: -1) == nil && bar.moving(.battery, rows: 1) == nil)
}

@Test func whatThisMacCannotShowKeepsItsPlace() {
    let whole = Bar(widgets: [.battery, .storage, .devices, .memory, .wipe]), hidden = { (widget: BarWidget) in widget == .battery || widget == .devices }
    let shown = whole.only { !hidden($0) }
    #expect(shown.widgets == [.storage, .memory, .wipe])
    #expect(whole.arranged(shown, hidden: hidden) == whole)
    #expect(whole.arranged(shown.moving(.wipe, by: -1)!, hidden: hidden).widgets == [.battery, .storage, .devices, .wipe, .memory])
    #expect(whole.arranged(shown.removing(.storage), hidden: hidden).widgets == [.battery, .devices, .memory, .wipe], "its neighbour is gone")
    // Taken out for good, and not only out of sight.
    #expect(whole.arranged(Bar(widgets: []), hidden: hidden).widgets == [.battery, .devices])
}

@Test func aSavedPanelComesBack() throws {
    let defaults = try #require(UserDefaults(suiteName: "bar-\(UUID())"))
    #expect(Bar.load(from: defaults) == .standard)
    for bar in [Bar(widgets: [.wipe, .memory, .speed]), Bar(widgets: []), .standard] {
        bar.save(in: defaults)
        #expect(Bar.load(from: defaults) == bar)
    }
    #expect(defaults.object(forKey: "bar") == nil, "the first one follows Dustpaw if it changes one day")
    // From a later version, or by hand.
    defaults.set(["memory", "weather", "memory", "wipe"], forKey: "bar")
    #expect(Bar.load(from: defaults).widgets == [.memory, .wipe])
    defaults.set(["weather"], forKey: "bar")
    #expect(Bar.load(from: defaults) == .standard)
    defaults.set(12, forKey: "bar")
    #expect(Bar.load(from: defaults) == .standard)
}

@Test func thePanelStaysOnTheScreen() {
    let all = Bar(widgets: BarWidget.allCases)
    // Under the menu bar, with some air, and its last line in sight.
    #expect(Bar.standard.room(on: 900) == Bar.standard.height && all.room(on: 600) == 600 - 14 - Bar.around)
    #expect(all.room(on: 600) + Bar.around < 600 && Bar.standard.height + Bar.around == 548)
}

@Test func anArrowMeansThereIsMore() {
    let vitals = Vitals(free: 1, disk: 2, used: 1, memory: 2, busy: nil, heat: nil, power: nil)
    var figures = BarFigures(vitals: vitals, speed: .init())
    #expect(BarWidget.allCases.filter(figures.hasMore) == [.memory, .processor, .battery, .network], "no other disk, no device")
    #expect(BarWidget.allCases.filter { !vitals.canShow($0) } == [.battery, .devices])
    figures.vitals.disks = [.init(name: "Backup", path: "/Volumes/Backup", free: 1, size: 2)]
    figures.vitals.devices = [.init(name: "Desk mouse", kind: "Mouse", percent: 64)]
    #expect(figures.hasMore(.storage) && !figures.hasMore(.devices) && figures.vitals.canShow(.devices), "one device is all on its tile")
    figures.vitals.devices.append(.init(name: "Keyboard", kind: "Keyboard", percent: 80))
    #expect(figures.hasMore(.devices))
}

@Test func theDetailsFitWhereTheyOpen() {
    #expect(BarDetails.lines(in: Bar.dial) == 5 && BarDetails.lines(in: 480) == 5)
    // The smallest panel with details: one tile over "Keep awake".
    #expect(BarDetails.lines(in: Bar(widgets: [.memory]).height) == 2 && BarDetails.lines(in: 0) == 1)
}

@Test func theBarOfTheNetworkIsItsShareOfTheConnection() {
    let traffic = Vitals.Traffic(down: 5_000_000, up: 250_000)
    #expect(traffic.share(of: nil) == 0.4, "40 of 100 Mbps")
    #expect(traffic.share(of: .init(down: 400, up: 4, latency: nil, server: nil)) == 0.5, "sending takes half of what it can")
    #expect(traffic.share(of: .init(down: 10, up: 10, latency: nil, server: nil)) == 1)
}

@Test func onlyAnAppWithWindowsCanQuit() {
    #expect(Sensors.App.canQuit("com.example.web", .regular) && Sensors.App.canQuit(nil, .regular))
    #expect(!Sensors.App.canQuit("com.example.helper", .accessory) && !Sensors.App.canQuit("com.apple.finder", .regular) && !Sensors.App.canQuit("local.dustpaw", .regular))
}

@Test func holdingEscapeEndsTheWipe() {
    let start = Date(timeIntervalSince1970: 0)
    func left(_ now: Double, held: Double? = nil) -> Int { Wipe.left(start, held: held.map { start + $0 }, hasKeys: true, now: start + now) }
    #expect(left(0) == 30 && left(0.9) == 30 && left(12.5) == 18 && left(30) == 0 && left(90) == 0)
    #expect(left(6, held: 5) == 24 && left(7, held: 5) == 0, "a cloth on the key is not enough")
}

/// Black screens over an app that still gets the keys: whatever the cloth types would go there, unseen.
@Test func theWipeEndsWhenTheKeysGoToAnotherApp() {
    let start = Date(timeIntervalSince1970: 0)
    func left(_ now: Double, hasKeys: Bool) -> Int { Wipe.left(start, held: nil, hasKeys: hasKeys, now: start + now) }
    #expect(left(0, hasKeys: false) == 30 && left(0.4, hasKeys: false) == 30, "macOS takes a moment to give them")
    #expect(left(0.5, hasKeys: false) == 0, "it refused")
    #expect(left(12, hasKeys: true) == 18 && left(12, hasKeys: false) == 0, "or took them back")
}

@Test func thePanelOfTheEditorIsAlwaysWhole() {
    for size in [CGSize(width: 724, height: 664), CGSize(width: 864, height: 754), CGSize(width: 1500, height: 1000)] {
        for widgets in [[], [.memory], Bar.standard.widgets, BarWidget.allCases] as [[BarWidget]] {
            let bar = Bar(widgets: widgets), tallest = BarWidget.allCases.map(bar.tallest).max()!, layout = BarLayout(size: size, tallest: tallest)
            #expect(tallest >= bar.height && layout.scale <= 1)
            #expect(layout.panelTop + (tallest + Bar.around) * layout.scale <= Double(size.height) - 20)
            #expect(layout.words.width >= 150 && Double(layout.words.maxX) < layout.panelLeft, "room to read, and never under the panel")
            for frame in bar.frames.values {
                let back = layout.inPanel(layout.center(frame))
                #expect(abs(back.x - frame.midX) < 0.01 && abs(back.y - frame.midY) < 0.01)
            }
        }
    }
}

@Test func theLibraryHasTwoGroups() {
    let shelf = BarLayout.shelf([.network, .devices, .wipe])
    #expect(shelf.titles == [false: 154, true: 406] && shelf.tops == [.network: 182, .devices: 286, .wipe: 434] && shelf.end == 500)
    #expect(BarLayout.shelf([.wipe]).titles == [true: 154])
    let small = BarLayout(size: CGSize(width: 724, height: 664), tallest: 40)
    #expect(small.overflow(500) == 0 && small.overflow(700) == 108)
}
