import SwiftUI
import Testing
@testable import Dustpaw

private func run(_ text: String, isPreview: Bool = true, of action: Dustpaw.Action = .clean) -> Run {
    var run = Run(action: action, isPreview: isPreview)
    text.split(separator: "\n").forEach { run.ingest(String($0)) }
    return run
}
private func thing(_ name: String, _ gigabytes: Double = 1) -> Thing { Thing(id: name, name: name, bytes: gigabytes * 1e9) }
private let start = Date(timeIntervalSinceReferenceDate: 1000), stage = Stage(size: CGSize(width: 864, height: 754))
private extension Orbit {
    /// Without cards or a cat: a find comes from the left.
    mutating func add(_ things: [Thing], at date: Date, exit: Way = .eaten) { show(things, at: date, from: { _ in CGPoint(x: -60, y: 100) }) { _ in exit } }
    func points(at date: Date) -> [String: CGPoint] { Dictionary(uniqueKeysWithValues: items.compactMap { item in spot(item, at: date, on: stage).map { (item.id, $0.point) } }) }
}

@MainActor @Test func theCatsPageIsNotMadeAgainOnStage() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), model = Model(file: file, mole: nil)
    defer { try? FileManager.default.removeItem(at: file) }
    func hero(_ stage: Stage?) -> some View { HeroView(height: 160, isNarrow: false, stage: stage).environment(model).environment(FilesModel()).environment(DaysModel()).environment(MapModel()).environment(AIModel()).frame(width: 864, height: 754) }
    let host = NSHostingView(rootView: hero(nil)); host.layoutSubtreeIfNeeded()
    func page(in view: NSView) -> CatWebView? { view as? CatWebView ?? view.subviews.lazy.compactMap(page).first }
    let page = try #require(page(in: host))
    host.rootView = hero(stage); host.layoutSubtreeIfNeeded()
    #expect(page.window == nil && page.isDescendant(of: host))
    host.rootView = hero(nil); host.layoutSubtreeIfNeeded()
    #expect(page.isDescendant(of: host))
}

@Test func aNewFileLandsInFrontAndTheOthersMakeRoom() throws {
    var orbit = Orbit(), names: [String] = [], date = start
    orbit.turn(at: 0.17, from: date)
    for name in ["Chrome", "Safari", "npm", "Xcode", "Slack", "Figma"] {
        names.append(name); orbit.add(names.map { thing($0) }, at: date)
        let new = try #require(orbit.items.first { $0.id == name })
        #expect(orbit.spot(new, at: date, on: stage)?.point == CGPoint(x: -60, y: 100), "from outside")
        // Ahead of the front by what the ring turned meanwhile.
        #expect(abs(new.slot.at(date) + orbit.turned(date) - Orbit.front) < 1e-9)
        date += 2
        let points = orbit.points(at: date), places = Array(points.values)
        #expect(points.count == names.count)
        for (i, a) in places.enumerated() { for b in places[(i + 1)...] { #expect(hypot(a.x - b.x, a.y - b.y) > 40, "\(points)") } }
    }
    // No jump when a list arrives in the middle of a move.
    orbit.add(names.map { thing($0) } + [thing("Zoom")], at: date); date += 0.3
    let before = orbit.points(at: date)
    orbit.add(names.dropFirst().map { thing($0) } + [thing("Zoom")], at: date)
    for (id, point) in orbit.points(at: date) { let old = try #require(before[id]); #expect(hypot(point.x - old.x, point.y - old.y) < 1, "\(id)") }
}

@Test func whatLeavesIsOutOnceItArrived() throws {
    var orbit = Orbit()
    orbit.add([thing("Chrome"), thing("Safari"), thing("npm")], at: start)
    let date = start + 5
    orbit.add([thing("npm")], at: date)
    #expect(orbit.items.count == 3 && orbit.meals.count == 2 && orbit.meals[0] != orbit.meals[1], "one bite after the other")
    let end = try #require(orbit.end), chrome = try #require(orbit.items.first { $0.id == "Chrome" })
    let last = try #require(orbit.spot(chrome, at: date + Orbit.meal - 0.001, on: stage)).point
    #expect(hypot(last.x - stage.mouth.x, last.y - stage.mouth.y) < 5 && orbit.spot(chrome, at: end, on: stage) == nil)
    // With Reduce motion, nothing flies.
    #expect(orbit.spot(chrome, at: date, on: stage, isStill: true) == nil)
    orbit.sweep(at: end + 0.001); #expect(orbit.items.map(\.id) == ["npm"])
}

@Test func twelveAtMostButAllAreCounted() {
    let things = (1...20).map { thing("\($0)", Double($0)) }
    #expect(Orbit.heaviest(things).map(\.id) == (9...20).map(String.init))
}

@Test func theStageFitsBothWindows() {
    for size in [CGSize(width: 864, height: 754), CGSize(width: 724, height: 664)] {
        let stage = Stage(size: size), ring = stride(from: 0, to: 6.28, by: 0.1).map(stage.point)
        // The words and the button need 170 points under the ring.
        #expect(ring.allSatisfy { $0.x > 40 && $0.x < size.width - 40 && $0.y < size.height - 170 }, "\(size)")
    }
}

@Test func theCatHasRoomAboveTheSliders() {
    #expect(Set(Report.order.map { Icon.of($0.value.name) }).count == Report.order.count, "an icon is all that tells a slider")
    #expect(Setting.places.count == Report.order.count && Setting.places.allSatisfy { abs($0) >= 0.4 && abs($0) <= 1 })
    for size in [CGSize(width: 864, height: 754), CGSize(width: 724, height: 664), CGSize(width: 1500, height: 1100)] {
        let stage = Stage(size: size, hasSliders: true), top = Double(stage.cat.y) - stage.catHeight / 2, feet = Double(stage.cat.y) + stage.catHeight / 2
        #expect(top >= 24 && Double(stage.deck.minY) - feet >= 24, "\(size)")
        #expect(stage.deck.minX >= 32 && stage.deck.maxX <= size.width - 32 && stage.step >= 32, "\(size)")
        #expect(stage.deck.maxY < size.height - 200, "the words and the button, \(size)")
        #expect(abs(stage.slider(9).x - stage.cat.x) < 1e-6, "the middle one is right under the cat")
    }
}

@Test func aSliderJoinsTheLineOnceItsSettingIsFine() throws {
    let checks = "➤ Broken Config Repair\n  ✓ All preference files valid\n➤ Network Cache Refresh\n  ○ Would refresh\n  ✓ DNS cache refreshed\n➤ Prevent Finder .DS_Store\n  ○ .DS_Store prevention enabled\n"
    func marks(_ sliders: [Setting]) -> [String: Setting.Mark] { Dictionary(uniqueKeysWithValues: sliders.map { ($0.name, $0.mark) }) }
    #expect(Set(marks(Setting.all(nil, nil, isRunning: false)).values) == [.waiting])

    let check = run(checks, of: .optimize), report = Report(run(checks + "=====\nWould apply 1 optimizations\n=====", of: .optimize))
    // An older report says nothing about a new check.
    let during = marks(Setting.all(check, report, isRunning: true))
    #expect(during["App settings"] == .fine && during["Website addresses"] == .aside && during["USB and network drives"] == .now && during["Usage data"] == .waiting)

    let found = marks(Setting.all(nil, report, isRunning: false))
    #expect(found["App settings"] == .fine && found["USB and network drives"] == .fix && found["Website addresses"] == .aside)
    #expect(found["Usage data"] == .aside, "never checked is not fine")

    // The repair starts from there, and the blue ones join the line.
    let repair = run("➤ Broken Config Repair\n", isPreview: false, of: .optimize), going = marks(Setting.all(repair, report, isRunning: true))
    #expect(Setting.all(repair, report, isRunning: true).first { $0.name == "App settings" }?.isOn == true, "a fine one never leaves the line")
    #expect(going["App settings"] == .now && going["USB and network drives"] == .fix && going["Website addresses"] == .aside)
    let done = run("➤ Prevent Finder .DS_Store\n  ✓ .DS_Store prevention enabled\n➤ Broken Config Repair\n", isPreview: false, of: .optimize)
    #expect(marks(Setting.all(done, report, isRunning: true))["USB and network drives"] == .fine)
}

@MainActor @Test func theRingBelongsToClean() {
    let model = Model(file: FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), mole: "/usr/bin/true")
    model.go(.optimize); #expect(model.isOnStage && model.cast == Cast(page: .optimize))
    model.go(.clean); #expect(model.cast.things.count == Run.areas.count && model.cast.parts == Run.areas.count)
}

/// The list says "npm cache", the report has cards.
@Test func aFindGoesToItsCard() {
    let list = "=== X ===\n/Users/me/Library/Caches/Google/Chrome/Default  # 1.42GB\n/Users/me/.npm/_cacache  # 2.14GB\n/Users/me/Library/Caches/Homebrew/downloads  # 1.3GB\n"
    let report = Report(run("=====\nPotential space: 4.86GB\n====="), items: Item.preview(list))
    #expect(report.card(of: thing("npm cache")) == "notice/Developer caches")
    #expect(report.card(of: thing("Chrome cache")) == "safe/Browser caches")
    #expect(report.card(of: thing("Something else")) == "notice/Developer caches", "the heaviest")
    #expect(!report.isEmpty && Report(run("=====\nNo significant reclaimable space detected, system already clean.\n=====")).isEmpty)
}

/// A fake Mole deletes two files, one after the other, and waits for the test each time.
@MainActor @Test func aFileIsEatenOnceTheLogSaysSo() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let paths = "=== Browsers ===\n/Users/me/Library/Caches/Arc  # 7.14GB\n/Users/me/Library/Caches/Google/Chrome/Default  # 1.42GB\n"
    let list = folder.appending(path: "clean-list.txt"), log = folder.appending(path: "operations.log"), mo = folder.appending(path: "mo")
    try paths.write(to: list, atomically: true, encoding: .utf8)
    // Other cleanups, a long time ago: more of them than what is read.
    try String(repeating: "[2020-01-01 10:00:00] [clean run=o] REMOVED /Users/me/Library/Caches/Arc (9GB)\n", count: 60_000).write(to: log, atomically: true, encoding: .utf8)
    try """
    #!/bin/bash
    if [ "$1" = history ]; then echo '{"sessions":[],"logs":{"operations":"\(log.path)"}}'; exit; fi
    removed() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] [clean run=t] $1" >> "\(log.path)"; }
    until [ -e "\(folder.path)/one" ]; do sleep 0.05; done
    echo "➤ Browsers"; removed "REMOVED /Users/me/Library/Caches/Arc (7.14GB)"; echo "  ✓ Arc cache · 7.14GB"
    until [ -e "\(folder.path)/two" ]; do sleep 0.05; done
    removed "REMOVED /Users/me/Library/Caches/Google/Chrome/Default (1.42GB)"; echo "  ✓ Chrome cache · 1.42GB"
    until [ -e "\(folder.path)/three" ]; do sleep 0.05; done
    echo =====; echo "Removed: 8.56GB"; echo =====
    """.write(to: mo, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mo.path)
    func wait(_ isDone: () -> Bool) async throws { for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }; try #require(isDone()) }
    func go(_ name: String) { FileManager.default.createFile(atPath: folder.appending(path: name).path, contents: nil) }

    let model = Model(file: folder.appending(path: "reports.json"), mole: mo.path)
    #expect(!model.isOnStage && model.cast.things.isEmpty, "three dots on the Overview")
    model.go(.clean); #expect(model.isOnStage && model.cast.things.count == Run.areas.count)
    model.finish(Report(run("=====\nPotential space: 8.56GB\nDetailed file list: \(list.path)\n====="), items: Item.preview(paths)))
    #expect(!model.isOnStage)
    model.apply()
    try await Task.sleep(for: .milliseconds(700))
    #expect(model.isOnStage && model.mood.act == .eating && model.eaten.isEmpty && model.headline.title == "Cleaning up.", "nothing is gone yet")
    #expect(Set(model.cast.things.map(\.name)) == ["Arc cache", "Chrome cache"])
    go("one"); try await wait { !model.eaten.isEmpty }
    #expect(model.eaten.map(\.file) == ["Arc cache"] && model.cast.things.map(\.name) == ["Chrome cache"] && model.headline.title == "≈ 7.1\u{00A0}GB freed.")
    #expect(model.way(of: thing("Arc cache", 7.14)) == .eaten)
    go("two"); try await wait { model.eaten.count == 2 }
    #expect(model.cast.things.isEmpty && model.headline.title == "≈ 8.6\u{00A0}GB freed." && model.isRunning && !model.isCelebrating)
    go("three"); try await wait { !model.isRunning }
    #expect(model.isCelebrating && model.isOnStage && model.headline.title == "8.56\u{00A0}GB freed.")
    try await wait { !model.isCelebrating }
    #expect(!model.isOnStage, "the cards take their place")
}

/// A resize of its page is drawn by WebKit a few frames later: that was the huge cat.
@MainActor @Test func theCatKeepsOneSizeAndIsOnlyScaled() {
    let box = CatBox()
    for width in [176.0, 408, 176, 468] {
        box.setFrameSize(CGSize(width: width, height: width / 1.1)); box.layoutSubtreeIfNeeded()
        #expect(box.web.frame.size == CatBox.drawn && abs(box.scale - width / CatBox.drawn.width) < 1e-9)
    }
}

/// What is on screen stays as it is until nobody sees it.
@MainActor @Test func aPageChangesOnlyOnceItIsOutOfSight() {
    let model = Model(file: FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), mole: "/usr/bin/true")
    var hidden: [() -> Void] = []
    model.turn = { hidden.append($0) }
    func hide() -> Int { defer { hidden = [] }; hidden.forEach { $0() }; return hidden.count }

    model.go(.clean)
    #expect(model.heading == .clean && model.page == .overview && !model.isOnStage, "the menu answers at once, the page waits")
    #expect(hide() == 1 && model.page == .clean && model.isOnStage)
    model.go(.history); #expect(model.page == .clean && hide() == 1 && model.page == .history)
    model.go(.files); #expect(model.page == .history && hide() == 1 && model.page == .files, "the cat comes back")
    model.go(.dev); #expect(model.page == .dev && hidden.isEmpty, "the pages of blocks share one place")
    model.go(.overview); model.go(.dev); #expect(model.page == .dev && hide() == 2 && model.page == .dev && model.heading == .dev, "the last click wins")

    model.preview(.optimize)
    #expect(model.page == .dev && !model.isRunning && hide() == 1 && model.page == .optimize && model.isRunning)
    model.cancel(); #expect(!model.isRunning && hidden.isEmpty, "the cat was on stage and stays there")

    // Cards take the place of the cat, and the other way round.
    model.finish(Report(run("➤ Prevent Finder .DS_Store\n  ○ .DS_Store prevention enabled\n=====\nWould apply 1 optimizations\n=====", of: .optimize)))
    #expect(!model.isOnStage)
    model.preview(.optimize); #expect(!model.isRunning && !model.isOnStage && hide() == 1 && model.isRunning && model.isOnStage)
    model.cancel(); #expect(model.isRunning && hide() == 1 && !model.isRunning && !model.isOnStage)
    model.apply(); #expect(!model.isRunning && !model.isOnStage && hide() == 1 && model.isRunning && model.isOnStage)
}

@MainActor @Test func aCheckupNeverStopsBetweenItsScans() {
    let file = FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), model = Model(file: file, mole: "/usr/bin/true")
    defer { model.cancel(); try? FileManager.default.removeItem(at: file) }
    model.go(.optimize)
    model.finish(Report(run("➤ Prevent Finder .DS_Store\n  ○ .DS_Store prevention enabled\n=====\nWould apply 1 optimizations\n=====", of: .optimize)))
    // Clean ends while the cards of Optimize are open: they have to leave first.
    var hidden: [() -> Void] = []; model.turn = { hidden.append($0) }
    model.next = .optimize; model.end(Report(run("Potential space: 0B")))
    #expect(hidden.count == 1 && model.next == .optimize && !model.checked.contains(.clean), "the menu waits with the page")
    model.turn = { $0() }; hidden.forEach { $0() }
    #expect(model.isRunning && model.run?.isCheckup == true && model.checked.contains(.clean) && model.isOnStage)
}

@Test func onlyTheEndOfTheLogIsRead() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).log")
    defer { try? FileManager.default.removeItem(at: file) }
    try "one\ntwo\nthree\n".write(to: file, atomically: true, encoding: .utf8)
    #expect(Model.tail(of: file.path, most: 6) == "three\n" && Model.tail(of: file.path) == "one\ntwo\nthree\n" && Model.tail(of: "/nowhere") == "")
}
