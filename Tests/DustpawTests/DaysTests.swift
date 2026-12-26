import AppKit
import Testing
@testable import Dustpaw

private let home = URL(fileURLWithPath: "/home")
/// Weeks start on Monday, in Paris.
private let paris = { var one = Calendar(identifier: .gregorian); one.timeZone = TimeZone(identifier: "Europe/Paris")!; one.firstWeekday = 2; return one }()
private func at(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }
private let now = at("2026-12-26T12:00:00Z")
private func file(_ path: String, _ size: Int = 10, _ added: String, changed: String? = nil) -> FileItem {
    var one = FileItem(path: "/home/" + path, size: size, length: size, changed: at(changed ?? added), used: at(added), kind: .videos, inode: 1, isPackage: false, isHidden: path.hasPrefix("."))
    one.added = at(added)
    return one
}
private func copy(_ path: String, _ bytes: Int, _ added: String, _ state: Block.State = .unused) -> DevBlocks.Thing {
    DevBlocks.things([Leftover(kind: .copy, path: "/home/" + path, name: "shop-app", root: "/home/" + path, owner: .tool(.claude), bytes: bytes, added: at(added), state: state)], [], [], [], sizes: [:], owners: [:])[0]
}
private func years(_ files: [FileItem], _ apps: [AppItem] = [], _ things: [DevBlocks.Thing] = [], counted: Set<String> = [], isWhole: Bool = false, calendar: Calendar = paris) -> [Block] {
    Days.years(files, apps, things, counted: counted, isWhole: isWhole, home: home, now: now, calendar: calendar)
}

@Test func aYearOpensDownToAThing() throws {
    let all = years([file("Movies/a.mov", 30, "2026-12-22T09:00:00Z"), file("Movies/b.mov", 5, "2026-03-01T09:00:00Z"), file("Movies/old.mov", 7, "2024-06-01T09:00:00Z")],
                    [AppItem(path: "/Applications/Notes.app", version: "2", size: 40, changed: at("2026-12-22T18:00:00Z"), opened: now, needsPassword: false)],
                    [copy("shop-app-2", 100, "2026-12-22T10:00:00Z")])
    #expect(all.map(\.name) == ["2024", "2026"] && all.map(\.bytes) == [7, 175], "a year with nothing is not there")
    let year = all[1], day = try #require(year.way(["12", "22"]).last)
    #expect(year.parts.map(\.name) == ["March", "December"] && day.name == "Tuesday 22")
    #expect(day.parts.map(\.name) == ["Projects", "Apps", "Videos"] && day.sizes == [.unused: 100, .inUse: 70], "an app is at the day of its update")
    #expect(day.owner == .tool(.claude) && year.way(["12", "22", "Projects", "copies", "copies shop-app"]).last?.things == ["/home/shop-app-2"])
    #expect(years([file("a.mov", 300, "2026-12-22T09:00:00Z")], [], [copy("shop-app-2", 100, "2026-12-22T10:00:00Z")])[0].parts[0].parts[0].owner == nil, "less than half of that day")
    #expect(day.parts.map(\.isPersonal) == [false, true, true] && Days.words(day.parts[2]).label(.unused) == "not opened for 6 months" && Days.words(day).label(.unused) == "no longer used")
}

private func app(_ name: String, _ size: Int, _ time: String) -> AppItem { AppItem(path: "/Applications/\(name).app", version: "2", size: size, changed: at("2026-12-22T\(time):00Z"), opened: now, needsPassword: false) }

@Test func aDaySaysWhatCame() throws {
    let day = "2026-12-22T09:00:00Z", apps = [app("Paint", 90, "14:45"), app("Notes", 40, "18:00"), app("Maps", 30, "18:00"), app("Chess", 20, "18:00")]
    func only(_ files: [FileItem], _ apps: [AppItem] = [], _ things: [DevBlocks.Thing] = []) throws -> Block { try #require(years(files, apps, things)[0].way(["12", "22"]).last) }
    let whole = try only([file("Downloads/a.mov", 60, day), file("b.mov", 5, day)], apps, [copy("shop-app-2", 10, day)])
    #expect(whole.about == "Mostly 4 apps: Paint, Notes, and 2 others." && whole.isStory)
    #expect(whole.parts[0].line == "4 added or updated." && whole.parts[0].lines.map(\.name) == ["Paint", "Notes", "Maps", "Chess"] && whole.parts[0].lines[0].date == at("2026-12-22T14:45:00Z"))
    #expect(whole.parts[1].lines.map(\.place) == ["Downloads", "Home folder"] && whole.parts[2].lines[0].name == "shop-app › shop-app-2" && whole.parts[2].lines[0].state == .unused)
    #expect(try only([], Array(apps.prefix(3))).about == "3 apps: Paint, Notes, and Maps." && only([], Array(apps.prefix(1))).about == "Only “Paint”.")
    #expect(try only([file("a.mov", 60, day), file("b.mov", 5, day)], Array(apps.suffix(2)), [copy("shop-app-2", 60, day)]).about == "2 videos, 1\u{00A0}AI\u{00A0}copy, and 2 apps.", "nothing is more than half of it")
}

/// Even with a single type of things: the day is what someone clicked.
@Test func aDayIsNeverSkipped() throws {
    let year = years([file("Downloads/a.mov", 60, "2026-12-22T09:00:00Z"), file("Downloads/b.mov", 5, "2026-12-22T09:00:00Z"), file("c.mov", 5, "2026-12-01T09:00:00Z")])[0]
    #expect(year.opened(["12", "22"]) == ["12", "22"] && year.opened(["12"]) == ["12"])
    #expect(year.opened(["12", "22", "Videos"]) == ["12", "22", "Videos", "folder Downloads"] && year.steps(["12", "22", "Videos", "folder Downloads"]).last == ["12", "22"])
}

@Test func theMonthsAreThereFromTheStart() {
    let year = Days.coming(now: now)
    #expect(year.id == "2026" && year.parts.count == 12 && year.parts.allSatisfy(\.isComing) && Days.coming(now: at("2026-03-05T12:00:00Z")).parts.map(\.name) == ["January", "February", "March"])
}

@Test func whatHasNoDayIsLeftOut() {
    let day = "2026-12-01T09:00:00Z"
    #expect(years([file(".vm/disk.raw", 10, day, changed: "2026-12-20T09:00:00Z")]).isEmpty, "it grows all the time")
    #expect(years([file(".models/one.gguf", 10, day, changed: "2026-11-01T09:00:00Z")]).count == 1)
    #expect(years([file("Movies/cut.mov", 10, day, changed: "2026-12-20T09:00:00Z")]).count == 1, "someone works on this one: it did arrive that day")
    #expect(years([file("a.mov", 10, "1970-01-01T00:00:00Z"), file("b.mov", 10, "2031-01-01T00:00:00Z")]).isEmpty, "no such days")
    #expect(years([file("code/shop/a.mov", 10, day), file("code/shop", 10, day), file("code/shopping.mov", 10, day)], counted: ["/home/code/shop"])[0].bytes == 10, "a project is counted once")
    #expect(years([file("a.mov", 10, day)], counted: ["/home"])[0].bytes == 10, "a home folder that is a repo hides nothing")
}

@Test func theDayThisMacWasSetUp() throws {
    let small = [file("a.mov", 10, "2026-05-04T09:00:00Z"), file("b.mov", 20, "2026-08-02T09:00:00Z"), file("c.mov", 5, "2026-05-20T09:00:00Z")]
    let year = years(small + [file("old.mov", 900, "2026-05-03T09:00:00Z")], isWhole: true)[0], day = try #require(year.way(["5", "3"]).last)
    #expect(day.name == "The day this Mac was set up" && day.sizes == [.unknown: 900] && year.grid?.apart == ["5": 900] && year.parts[0].grid?.apart == ["3": 900])
    #expect(day.parts[0].sizes == [.unused: 900], "inside, each thing says what it is")
    #expect(years(small + [file("old.mov", 30, "2026-05-03T09:00:00Z")], isWhole: true)[0].way(["5", "3"]).last?.name == "Sunday 3", "less than half")
    #expect(years(small + [file("game.mov", 200, "2026-12-03T09:00:00Z")], isWhole: true)[0].way(["12", "3"]).last?.name == "Thursday 3", "too much was here before")
    #expect(years(small + [file("old.mov", 900, "2026-05-03T09:00:00Z")])[0].way(["5", "3"]).last?.name == "Sunday 3", "not before everything is read")
    // As high as there is room, and the others keep their own scale.
    let shelf = Shelf(of: year, in: CGSize(width: 800, height: 500)), may = shelf.columns[0], august = shelf.columns[1]
    #expect(may.block.name == "May" && may.bars[0].frame.minY >= 44 && august.bars[0].frame.height > may.frame.height * 0.4)
    #expect(may.bars.contains { $0.slice.state == .unknown } && may.bars.last!.frame.maxY <= may.frame.height)
}

@Test func aMonthIsAGridOfWeeks() throws {
    let night = [file("a.mov", 10, "2026-12-21T23:30:00Z")]
    #expect(years(night)[0].parts[0].parts[0].name == "Tuesday 22", "half past midnight in Paris")
    var york = paris; york.timeZone = TimeZone(identifier: "America/New_York")!; york.firstWeekday = 1
    let there = years(night, calendar: york)[0].parts[0]
    #expect(there.parts[0].name == "Monday 21" && there.grid?.heads.first == "Sun" && there.grid?.cells.firstIndex { $0?.id == "1" } == 2)
    let grid = try #require(years([file("a.mov", 10, "2026-08-12T09:00:00Z")])[0].parts[0].grid)
    #expect(grid.heads == ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"] && grid.cells.firstIndex { $0?.id == "1" } == 5 && grid.cells.count == 36, "August 2026 takes six weeks")
}

@Test(arguments: [CGSize(width: 676, height: 510), CGSize(width: 816, height: 600)]) func aWholeMonthFits(size: CGSize) throws {
    let month = years((1...31).map { file("\($0).mov", $0 * 1000, "2026-08-\($0 < 10 ? "0" : "")\($0)T09:00:00Z") })[0].parts[0], shelf = Shelf(of: month, in: size)
    #expect(shelf.columns.count == 31 && shelf.notes.count == 7, "no \"others\", and the days of the week")
    for one in shelf.columns { #expect(one.frame.maxX <= size.width + 0.1 && one.frame.maxY <= size.height + 0.1 && one.bars[0].frame.minY >= 40 && one.bars.last!.frame.maxY <= one.frame.height) }
    #expect(Set(shelf.columns.map(\.frame.minY)).count == 6 && shelf.columns[30].bars[0].frame.height > shelf.columns[0].bars[0].frame.height)
    // The first is a Saturday.
    #expect(shelf.next(from: Aim(block: "1"), .right)?.block == "2" && shelf.next(from: Aim(block: "2"), .right)?.block == "3" && shelf.next(from: Aim(block: "1"), .down)?.block == "8" && shelf.next(from: Aim(block: "3"), .up)?.block == "1" && shelf.next(from: Aim(block: "31"), .down)?.block == "31")
    let tenth = shelf.columns[9].frame
    #expect(shelf.aim(at: CGPoint(x: tenth.midX, y: tenth.maxY - 8)) == Aim(block: "10") && shelf.frame(of: ["10", "Videos"]) == tenth, "a day opens whole")
}

@Test func earlierAndLater() {
    let all = years([file("a.mov", 1, "2024-06-01T09:00:00Z"), file("b.mov", 1, "2026-03-01T09:00:00Z"), file("c.mov", 1, "2026-03-09T09:00:00Z")])
    func step(_ by: Int, _ year: String, _ trail: String...) -> [String]? { Days.step(by, from: trail, year: year, in: all).map { [$0.year] + $0.trail } }
    #expect(step(-1, "2026") == ["2024"] && step(1, "2026") == nil && step(-1, "2026", "3") == ["2024", "6"])
    #expect(step(1, "2026", "3", "1") == ["2026", "3", "9"] && step(-1, "2026", "3", "1") == ["2024", "6", "1"] && step(1, "2026", "3", "1", "Videos") == nil)
}

/// The day a file arrived is not the one it was made.
@Test func aFileKnowsWhenItArrived() throws {
    let place = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())")
    try FileManager.default.createDirectory(at: place.appending(path: ".models"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: place) }
    for name in ["a.mov", ".models/b.gguf"] {
        try Data(repeating: 1, count: 1_100_000).write(to: place.appending(path: name))
        try FileManager.default.setAttributes([.modificationDate: at("2019-01-01T00:00:00Z")], ofItemAtPath: place.appending(path: name).path)
    }
    let items = HomeScan.read(place).items
    #expect(items.count == 2 && items.allSatisfy { $0.changed == at("2019-01-01T00:00:00Z") && abs($0.added.timeIntervalSinceNow) < 60 })
}
