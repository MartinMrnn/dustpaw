import Foundation
import Testing
@testable import Dustpaw

/// Each line is a widget, its size and its place, from 0 to 11.
private func board(_ lines: String...) -> Board { Board(saved: lines) ?? Board(places: [:]) }
/// Six medium cards, two on each row.
private let six = board("processor 2 0", "memory 2 2", "disk 2 4", "network 2 6", "battery 2 8", "processes 2 10")
/// Two small ones and three medium ones, with an empty place in every row.
private let airy = board("disk 2 0", "temperature 1 3", "appMemory 2 5", "uptime 1 8", "processor 2 10")
private let center = { (spot: Int, size: Int) in Board.Place(spot: spot, size: size).center }

@Test func theFirstBoardIsFullOnEveryMac() {
    #expect(Board.standard { _ in true }.saved == ["age 1 0", "disk 2 1", "battery 1 3", "appMemory 2 4", "category 2 6", "temperature 1 8", "processor 2 9", "uptime 1 11"])
    // What a Mac has nothing for never leaves a hole.
    for missing: Set<WidgetKind> in [[], [.temperature], [.battery, .age], [.battery, .age, .temperature]] {
        let board = Board.standard { !missing.contains($0) }
        #expect(board.places.values.reduce(0) { $0 + $1.size } == 12 && missing.isDisjoint(with: board.places.keys), "\(missing)")
    }
}

@Test func anEmptyPlaceStaysEmpty() throws {
    // From the top row to the bottom one, with room left above.
    let (down, out) = airy.dropping(.temperature, size: 1, at: center(9, 1))
    #expect(down == board("disk 2 0", "temperature 1 9", "appMemory 2 5", "uptime 1 8", "processor 2 10") && out.isEmpty)
    #expect(airy.removing(.disk).places == airy.places.filter { $0.key != .disk }, "nobody moves")
    #expect(airy.dropping(.temperature, size: 1, at: CGPoint(x: 3.8, y: 0.2)).board == airy, "barely lifted")
    // Past the edges, the nearest place still counts.
    #expect(airy.dropping(.temperature, size: 1, at: CGPoint(x: -40, y: 40)).board.places[.temperature]?.spot == 8)
}

@Test func whatIsInTheWayStepsAside() {
    // Only the one it covers moves, to the nearest free place.
    #expect(airy.dropping(.temperature, size: 1, at: center(5, 1)).board == board("disk 2 0", "temperature 1 5", "appMemory 2 6", "uptime 1 8", "processor 2 10"))
    // On a full board, the place it left is the only free one: they swap.
    #expect(six.dropping(.processor, size: 2, at: center(10, 2)).board == board("processes 2 0", "memory 2 2", "disk 2 4", "network 2 6", "battery 2 8", "processor 2 10"))
    // Two small ones for a medium one.
    let small = board("memory 2 0", "uptime 1 10", "age 1 11", "disk 2 4", "network 2 6", "battery 2 8", "processor 2 2")
    #expect(small.dropping(.memory, size: 2, at: center(10, 2)).board.places.filter { [.uptime, .age].contains($0.key) }.values.map(\.spot).sorted() == [0, 1])
}

@Test func aMediumWidgetNeedsTwoPlacesSideBySide() throws {
    // Two free places, but apart: its neighbour makes room.
    let apart = board("processor 2 0", "memory 2 2", "disk 2 4", "network 2 6", "graphics 1 9", "age 1 10")
    #expect(try #require(apart.resizing(.graphics, to: 2)) == board("processor 2 0", "memory 2 2", "disk 2 4", "network 2 6", "graphics 2 9", "age 1 11"))
    // Six medium ones: none can stand in the middle of a row, it goes next to it.
    #expect(try #require(six.dropping(.processor, size: 2, at: center(5, 2)).board.places[.processor]).column != 1)
}

@Test func everyDropHasAPlace() {
    // Every row of small, medium and empty places, on every other row: nobody is lost, nobody overlaps.
    var rows: [[(Int, Int)]] = []
    func fill(_ column: Int, _ row: [(Int, Int)]) {
        guard column < 4 else { rows.append(row); return }
        fill(column + 1, row)
        for size in 1...2 where column + size <= 4 { fill(column + size, row + [(column, size)]) }
    }
    fill(0, [])
    #expect(rows.count == 29)
    var tried = 0
    for a in 0..<29 { for b in 0..<29 { for c in 0..<29 where (a * 841 + b * 29 + c) % 97 == 0 {
        let spots = [a, b, c].enumerated().flatMap { row, kind in rows[kind].map { (row * 4 + $0.0, $0.1) } }
        let board = Board(places: Dictionary(uniqueKeysWithValues: zip(WidgetKind.allCases, spots).map { ($0, Board.Place(spot: $1.0, size: $1.1)) }))
        for (widget, place) in board.places { for target in Board.Place.all(place.size) {
            let (new, out) = board.dropping(widget, size: place.size, at: target.center), taken = new.places.values.flatMap { $0.spot..<$0.spot + $0.size }
            tried += 1
            guard out.isEmpty, new.places.count == board.places.count, Set(taken).count == taken.count, new.places[widget] == target || place.size == 2 && target.column == 1 else { Issue.record("\(board.saved) \(widget) \(target)"); return }
        } }
    } } }
    #expect(tried > 10_000)
}

@Test func addingRemovingAndResizing() throws {
    #expect(six.adding(.uptime) == nil, "full")
    let roomy = six.removing(.network)
    #expect(roomy.adding(.memory) == nil, "never twice")
    let more = try #require(roomy.adding(.uptime))
    #expect(more.places[.uptime]?.spot == 6 && more.resizing(.uptime, to: 2) == nil, "the first free place")
    #expect(try #require(six.resizing(.memory, to: 1)).adding(.graphics) != nil)
    #expect(try #require(more.adding(.graphics)).resizing(.graphics, to: 2) == nil, "no room to grow")
}

@Test func aResizedWidgetStaysNearItsPlace() throws {
    // In the last column, it grows to the left and sends its neighbour away, not itself to the next row.
    let row = board("processor 1 0", "memory 1 1", "disk 1 2", "battery 1 3")
    #expect(try #require(row.resizing(.battery, to: 2)).places[.battery]?.spot == 2)
    #expect(try #require(row.resizing(.memory, to: 2)) == board("processor 1 0", "memory 2 1", "disk 1 6", "battery 1 3"), "only its neighbour moves")
    let smaller = try #require(six.resizing(.network, to: 1))
    #expect(smaller.places[.network]?.spot == 6 && smaller.resizing(.network, to: 1) == nil)
    #expect(smaller.resizing(.network, to: 2) == six)
}

@Test func aPulledCornerFollowsThenResists() {
    func pull(_ width: Double, canGrow: Bool = true) -> (width: Double, size: Int) { Board.stretch(to: width, small: 200, medium: 412, canGrow: canGrow) }
    #expect([200, 250, 305, 307, 412].map { pull($0).width } == [200, 250, 305, 307, 412], "under the pointer")
    #expect([100, 200, 305, 307, 412, 900].map { pull($0).size } == [1, 1, 1, 2, 2, 2], "the nearest size, both ways")
    #expect((412.01...430).contains(pull(900).width) && (182...199.99).contains(pull(20).width))
    #expect(pull(412, canGrow: false).size == 1 && (200.01...218).contains(pull(412, canGrow: false).width), "a full board")
}

@Test func onAFullBoardTheNearestWidgetsGiveWay() {
    let (one, out) = six.dropping(.uptime, size: 1, at: CGPoint(x: 2.5, y: 1.5))
    #expect(out == [.network] && one == board("processor 2 0", "memory 2 2", "disk 2 4", "uptime 1 6", "battery 2 8", "processes 2 10"), "the rest of its room stays empty")
    let small = Board(places: Dictionary(uniqueKeysWithValues: WidgetKind.allCases.prefix(12).enumerated().map { ($1, Board.Place(spot: $0, size: 1)) }))
    let two = small.dropping(.uptime, size: 2, at: CGPoint(x: 1, y: 0.5))
    #expect(Set(two.out) == Set(WidgetKind.allCases.prefix(2)) && two.board.places[.uptime]?.spot == 0 && two.board.places.count == 11)
}

@Test func theArrowsMoveOnePlace() throws {
    #expect(try #require(airy.moving(.temperature, rows: 1)) == board("disk 2 0", "temperature 1 7", "appMemory 2 5", "uptime 1 8", "processor 2 10"))
    #expect(try #require(airy.moving(.temperature, columns: -1)).places[.temperature]?.spot == 2)
    #expect(airy.moving(.temperature, columns: 1) == nil && airy.moving(.temperature, rows: -1) == nil && airy.moving(.disk, columns: -1) == nil, "the edges")
    // Over a neighbour, they swap. In the middle of a full row, there is no room for a medium one: it goes past.
    #expect(try #require(airy.moving(.disk, columns: 1)).places[.disk]?.spot == 1)
    #expect(try #require(six.moving(.processor, columns: 1)) == board("memory 2 0", "processor 2 2", "disk 2 4", "network 2 6", "battery 2 8", "processes 2 10"))
}

@Test func aSavedBoardComesBack() {
    for board in [six, airy] { #expect(Board(saved: board.saved) == board) }
    #expect(Board(saved: []) == Board(places: [:]), "everything was removed on purpose")
    #expect(Board(saved: ["{}", "memory", "memory 7", "memory 2 1 1"]) == nil)
    #expect(Board(saved: ["memory 1 5", "hologram 2 0", "memory 2 8", "uptime 2 0", "disk 2 10"])?.saved == ["memory 1 5", "disk 2 10"])
    // Off the board, across two rows, or on another one: the first free place.
    #expect(Board(saved: ["memory 1 5", "disk 1 5", "network 2 3", "uptime 1 40"])?.saved == ["disk 1 0", "network 2 1", "uptime 1 3", "memory 1 5"])
}

@Test func aBoardFromBeforeOpensAsItWas() {
    // Until 1.4.1, no place was saved: each widget went to the first one where it fitted.
    #expect(Board(saved: ["processor 1", "memory 2", "disk 2", "uptime 1"])?.saved == ["processor 1 0", "memory 2 1", "uptime 1 3", "disk 2 4"])
    #expect(Board(saved: ["processor 2", "memory 2", "disk 2", "network 2", "battery 2", "processes 2"]) == six)
    #expect(Board(saved: WidgetKind.allCases.map { "\($0.rawValue) 2" })?.places.count == 6, "too many: the first ones stay")
    // Every order of small and medium widgets that took 12 places at most.
    func check(_ sizes: [Int]) {
        let lines = zip(WidgetKind.allCases.filter { $0.sizes.contains(2) }, sizes).map { "\($0.rawValue) \($1)" }
        if sizes.count <= 12, Board(saved: lines)?.places.count != sizes.count, !sizes.isEmpty { Issue.record("\(sizes)") }
        for size in 1...2 where sizes.count < 12 && sizes.reduce(size, +) <= 12 { check(sizes + [size]) }
    }
    check([])
}

@Test func theLibraryIsSortedByGroup() {
    let groups = WidgetKind.allCases.map(\.group)
    #expect(zip(groups, groups.dropFirst()).filter { $0 != $1 }.count == WidgetGroup.allCases.count - 1, "each group in one piece")
    #expect(WidgetGroup.allCases.allSatisfy(groups.contains) && groups.first == WidgetGroup.allCases.first)
}

@Test func onlyRealTemperaturesCount() {
    let heat = Sensors.heat([("PMU tdie1", 41.2), ("PMU tdie2", 46.8), ("PMU tdie3", -22), ("PMU2 tdie1", 90), ("NAND CH0 temp", 40), ("gas gauge battery", 400)])
    #expect(heat == .init(chip: 46.8, storage: 40, battery: nil))
    #expect(Sensors.heat([("NAND CH0 temp", 40)]) == nil && Sensors.heat([]) == nil)
}

@Test func anAppCountsAllItsProcesses() {
    let apps = Sensors.apps([("/Applications/Web.app/Contents/MacOS/Web", 100, 4), ("/usr/libexec/helperd", 250, 1), ("/Applications/Web.app/Contents/Frameworks/Web Helper.app/Contents/MacOS/Web Helper", 200, 3), ("", 900, 9)])
    #expect(apps == [.init(name: "Web", bytes: 300, path: "/Applications/Web.app", time: 7), .init(name: "helperd", bytes: 250, path: nil, time: 1)], "its icon is the one of the outer app")
}

@Test func thisMacAnswers() async {
    let reading = Sensors.read(Set(WidgetKind.allCases))
    #expect(!reading.apps.isEmpty)
    // A Mac without sensors, or a virtual one, says nothing: that is fine too.
    if let heat = reading.heat { #expect((1...129).contains(heat.chip)) }
    if let graphics = reading.graphics { #expect((0...100).contains(graphics)) }
    #expect(Sensors.read([]).apps.isEmpty)
    let storage = await Storage.read(FileManager.default.temporaryDirectory.appending(path: "nobody"), isWhole: true)
    #expect(storage.shares["macOS"] ?? 0 > 1_000_000_000 && storage.sources[.apple] ?? 0 > 0 && storage.shares["Caches"] == 0)
}

@Test func anAppSaysWhereItComesFrom() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "apps-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    func app(_ name: String, _ files: [String: String]) throws -> String {
        for (path, text) in files {
            let file = folder.appending(path: "\(name).app/\(path)")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        return folder.appending(path: "\(name).app").path
    }
    func plist(_ id: String) -> String { #"<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>\#(id)</string></dict></plist>"# }
    #expect(Storage.Source(of: try app("Web", ["Contents/Info.plist": plist("org.example.web")])) == .downloaded)
    #expect(Storage.Source(of: try app("Todo", ["Contents/Info.plist": plist("org.example.todo"), "Contents/_MASReceipt/receipt": "x"])) == .store)
    #expect(Storage.Source(of: try app("Pocket", ["Wrapper/iTunesMetadata.plist": "x"])) == .store)
    #expect(Storage.Source(of: try app("Slides", ["Contents/Info.plist": plist("com.apple.slides"), "Contents/_MASReceipt/receipt": "x"])) == .apple)
    #expect(Storage.Source(of: "/System/Applications/Chess.app") == .apple)
}

@Test func theCategoriesAddUpToTheDisk() {
    let home = URL(fileURLWithPath: "/home"), storage = Storage(sources: [.downloaded: 20, .apple: 5], shares: ["macOS": 30, "Caches": 4, "App data": 8, "Developer": 2])
    func names(_ scan: HomeScan?) -> [String] { storage.categories(used: 200, scan: scan, home: home).map { "\($0.name) \($0.bytes)" } }
    #expect(names(nil) == ["macOS 30", "Apps 25", "App data 8", "Caches 4", "Other 133"])
    var scan = HomeScan(); scan.kinds = [.photos: 60, .documents: 12, .music: 1, .developer: 9]
    #expect(names(scan) == ["Photos 60", "macOS 30", "Apps 25", "Documents 12", "Developer 11", "Other 62"])
    // Nothing is shown smaller than it is.
    scan.refused = [.init(path: "/home/Pictures/Photos Library.photoslibrary", isProtected: true)]
    #expect(names(scan) == ["macOS 30", "Apps 25", "Documents 12", "Developer 11", "App data 8", "Other 114"])
    scan.refused = [.init(path: "/home/Documents", isProtected: true)]
    #expect(names(scan) == names(nil))
    #expect(storage.categories(used: 10, scan: nil, home: home).last?.name == "Caches", "copies can share their place on the disk")
}

@MainActor @Test func whoeverHadTheWidgetIsNotAskedAgain() throws {
    let name = "files-\(UUID())", defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(["disk 2 0", "category 2 2"], forKey: "widgets")
    #expect(FilesModel(defaults: defaults).isAllowed)
    // From a first launch with this version, having it there says nothing.
    defaults.set(false, forKey: "readsFiles")
    #expect(!FilesModel(defaults: defaults).isAllowed)
}

@Test func withoutTheHomeFolderOnlyTheSystemAndTheAppsHaveASize() async throws {
    let home = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())"), folder = home.appending(path: "Library/Application Support")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    try Data(repeating: 1, count: 9000).write(to: folder.appending(path: "a"))
    #expect(await Storage.read(home, isWhole: true).shares["App data"] ?? 0 >= 12288)
    let storage = await Storage.read(home, isWhole: false)
    #expect(storage.shares["App data"] == 0 && storage.shares["Caches"] == 0)
    #expect(storage.categories(used: 1 << 50, scan: nil, home: home).map(\.name).sorted() == ["Apps", "Other", "macOS"])
}

@MainActor @Test func anAppSaysItsShareOfTheMemory() {
    func amount(_ gigabytes: Double) -> String { AppDetail.amount(.init(name: "Web", bytes: gigabytes * 1_073_741_824, path: nil), 16 * 1_073_741_824) }
    #expect(amount(4) == "4\u{A0}GB, 25% of 16\u{A0}GB")
    #expect(amount(0.05).hasSuffix(", less than 1% of 16\u{A0}GB"))
}

@Test func otherSaysWhatItHolds() {
    let home = URL(fileURLWithPath: "/home"), storage = Storage(sources: [.apple: 25], shares: ["macOS": 30, "Caches": 4, "App data": 8])
    func other(_ scan: HomeScan?, used: Int = 200) -> [String] { storage.categories(used: used, scan: scan, home: home).last!.holds.map { "\($0.name) \($0.bytes)" } }
    var scan = HomeScan(); scan.kinds = [.photos: 60, .documents: 12, .music: 1, .developer: 9]
    #expect(other(scan) == ["App data 8", "Caches 4", "Music 1", "Everything else 51"])
    #expect(other(scan, used: 140) == ["App data 8", "Caches 4", "Music 1"], "copies can share their place on the disk")
    #expect(other(nil) == ["Your files 0"], "not read yet")
    scan.refused = [.init(path: "/home/Pictures/Photos Library.photoslibrary", isProtected: true)]
    #expect(other(scan) == ["Your photos 0", "Caches 4", "Music 1"])
}

@Test(arguments: [(CGSize(width: 168, height: 136), false), (CGSize(width: 377, height: 136), true)]) func eachTileTakesItsShareOfTheDisk(size: CGSize, isWide: Bool) {
    func tiles(_ parts: [Int], free: Int) -> [DiskTiles.Tile] {
        let parts = parts.enumerated().map { Storage.Part(name: $0 == parts.count - 1 ? "Other" : "\($0)", bytes: $1) }
        return DiskTiles.layout(parts, used: Double(parts.reduce(0) { $0 + $1.bytes }), free: Double(free), in: size, isWide: isWide)
    }
    let whole = CGRect(x: 0, y: 0, width: size.width + 2, height: size.height + 2)
    // A usual disk, a nearly full one with a tiny category, a full one, an empty one.
    for (parts, free) in [([65, 38, 33, 22, 20, 104], 213), ([1710, 1180, 620, 410, 12, 920], 92), ([500, 1, 1, 1, 1, 1], 0), ([1], 99)] {
        let all = tiles(parts, free: free), total = Double(parts.reduce(free, +))
        #expect(all.map(\.part.bytes) == parts + [free] && all.last?.id == "Free")
        for (i, tile) in all.enumerated() {
            #expect(abs(tile.frame.width * tile.frame.height / (whole.width * whole.height) - Double(tile.part.bytes) / total) < 0.0001)
            #expect(whole.insetBy(dx: -0.01, dy: -0.01).contains(tile.frame))
            for other in all.dropFirst(i + 1) { let both = tile.frame.intersection(other.frame); #expect(both.isNull || both.width * both.height < 0.01) }
        }
    }
    #expect(DiskTiles.layout([.init(name: "macOS", bytes: 5)], used: 5, free: 5, in: .zero, isWide: isWide).count == 2, "before the window has a size")
}

@MainActor @Test func theHomeFolderIsReadOnlyOnceAllowed() async throws {
    let home = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    for (name, size) in ["a.txt": 5000, "b.JPG": 9000, "c.mp3": 5000, "d.mov": 5000, ".secret": 90_000] { try Data(repeating: 1, count: size).write(to: home.appending(path: name)) }
    let name = "files-\(UUID())", defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let files = FilesModel(home: home, defaults: defaults) { Storage(sources: [:], shares: ["home": $1 ? 1 : 0], isWhole: $1) }
    await files.weigh(isWhole: false)
    #expect(files.scan == nil && files.storage?.shares == ["home": 0] && !files.isAllowed, "macOS has nothing to ask")
    // The button in the widget. What was read without the home folder is read again at once.
    files.read()
    #expect(files.isAllowed && FilesModel(home: home, defaults: defaults).isAllowed, "remembered")
    await files.weigh(isWhole: true)
    let first = try #require(files.storage?.date)
    #expect(files.storage?.shares == ["home": 1])
    await files.weigh(isWhole: true)
    for _ in 0..<100 where files.scan == nil { try await Task.sleep(for: .milliseconds(20)) }
    #expect(files.scan?.kinds == [.documents: 8192, .photos: 12288, .music: 8192, .videos: 8192, .developer: 90112] && files.storage?.date == first, "read once")
}

private func snapshot(_ more: String = "", battery: Bool = true) throws -> Snapshot {
    try Snapshot.decode(#"{"hardware":{"model":"Mac mini","cpu_model":"Apple M4"},"health_score":90,"cpu":{"usage":3.5,"load1":1.2,"logical_cpu":10},"memory":{"used":1,"total":2,"used_percent":50,"swap_used":0,"pressure":"normal"},"disks":[{"used":1,"total":2,"used_percent":50,"external":false}]"#
        + (battery ? #","batteries":[{"percent":78,"status":"discharging","time_left":"6:42","capacity":96}]"# : "") + more + "}")
}
@MainActor private func model(_ defaults: UserDefaults, heat: Sensors.Heat? = nil) -> Model {
    Model(file: FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), defaults: defaults) { widgets in .init(heat: widgets.contains(.temperature) ? heat : nil) }
}

@Test func whatMoleAddsIsRead() throws {
    let s = try snapshot(#","disk_io":{"read_rate":1.5,"write_rate":0},"uptime":"3d 4h","procs":612,"bluetooth":[{"name":"Buds","connected":true,"battery":"Left 100 %, Right 97 %"},{"name":"Mouse","connected":false,"battery":"40%"},{"name":"Pen","connected":true,"battery":""}]"#)
    #expect(s.diskIo?.readRate == 1.5 && s.uptime == "3d 4h" && s.procs == 612)
    #expect(s.bluetooth?.map(\.level) == [97, nil, nil])
    #expect(try snapshot().diskIo == nil, "an older Mole still works")
}

@Test func aBatteryHasAnAge() {
    let years = [nil, 0, 12, 97, 1000, 1400].map { Snapshot.Battery(percent: 78, status: "discharging", timeLeft: "", capacity: 96, cycleCount: $0).humanYears }
    #expect(years == [nil, 0, 1, 8, 80, 112])
}

@MainActor @Test func theBoardSurvivesARestart() async throws {
    let defaults = try #require(UserDefaults(suiteName: "test-\(UUID())"))
    let first = model(defaults)
    try await first.take(snapshot())
    let standard = first.board
    #expect(first.isStandard && standard.places[.disk]?.spot == 0 && standard.places[.network] == nil && standard.places.count == 7)
    first.arrange(first.board.removing(.category))
    let second = model(defaults)
    try await second.take(snapshot())
    #expect(second.board == standard.removing(.category) && !second.isStandard && second.library.contains(.category))
    second.restoreBoard()
    let third = model(defaults)
    try await third.take(snapshot())
    #expect(third.board == standard)
    // Arranged with an earlier version, which saved no place: nothing moves.
    defaults.set(["processor 2", "memory 2", "disk 2", "network 2", "battery 2", "processes 2"], forKey: "widgets")
    let fourth = model(defaults)
    try await fourth.take(snapshot())
    #expect(fourth.board == six)
}

@MainActor @Test func aWidgetWithoutDataStepsAside() async throws {
    let defaults = try #require(UserDefaults(suiteName: "test-\(UUID())"))
    defaults.set(["memory 2 0", "temperature 1 2", "battery 2 5", "uptime 1 11"], forKey: "widgets")
    let cold = model(defaults)
    try await cold.take(snapshot(battery: false))
    #expect(cold.board.saved == ["memory 2 0"] && !cold.library.contains(.temperature) && !cold.library.contains(.battery))
    // Hidden, not forgotten: they come back where they were, or next to it when somebody took their place.
    cold.arrange(try #require(cold.board.adding(.processor)))
    let warm = model(defaults, heat: .init(chip: 46, storage: nil, battery: nil))
    try await warm.take(snapshot(#","uptime":"1h 2m""#))
    #expect(warm.board.saved == ["memory 2 0", "processor 1 2", "temperature 1 3", "battery 2 5", "uptime 1 11"] && warm.heat.count == 1)
    // Their room is taken: they go to the library.
    try await cold.take(snapshot(battery: false))
    cold.arrange(board("processor 2 0", "memory 2 2", "disk 2 4", "network 2 6", "processes 2 8", "cleanup 2 10"))
    let full = model(defaults, heat: .init(chip: 46, storage: nil, battery: nil))
    try await full.take(snapshot())
    #expect(full.board.places.count == 6 && full.library.contains(.temperature) && full.library.contains(.battery))
}

@MainActor @Test func theFirstLineIsNotTheWholeMac() async throws {
    let defaults = try #require(UserDefaults(suiteName: "test-\(UUID())")), mac = model(defaults)
    let line = #"{"hardware":{"model":"MacBook Air","cpu_model":"Apple M4"},"health_score":90,"cpu":{"usage":3.5,"load1":1.2,"logical_cpu":10},"memory":{"used":1,"total":2,"used_percent":50,"swap_used":0,"pressure":"normal"},"disks":[{"used":1,"total":2,"used_percent":50,"external":false}],"uptime":"3d 4h""#
    let laptop = try Snapshot.decode(line + "}"), whole = try Snapshot.decode(line + #","batteries":[{"percent":78,"status":"discharging","time_left":"6:42","capacity":96,"cycle_count":97}]}"#)
    await mac.take(laptop, isFirst: true)
    let early = mac.board
    #expect(early.places[.age]?.spot == 0 && early.places[.battery]?.spot == 3 && !mac.isComplete, "the battery keeps its place")
    await mac.take(whole)
    #expect(mac.board == early, "nothing moves when the rest comes in")
    await mac.take(laptop, isFirst: true)
    #expect(mac.snapshot?.batteries?.count == 1 && mac.cpu.count == 2, "after a pause, the last figures stay")
}

@MainActor @Test func escapeDropsThenCloses() async throws {
    let mac = model(try #require(UserDefaults(suiteName: "test-\(UUID())")))
    mac.toggleEditing(); #expect(!mac.isEditing, "nothing to edit yet")
    try await mac.take(snapshot())
    mac.toggleEditing(); mac.isDragging = true
    mac.stepBack(); #expect(mac.isEditing && !mac.isDragging)
    mac.stepBack(); #expect(!mac.isEditing)
    mac.toggleEditing(); mac.go(.history); #expect(!mac.isEditing)
    mac.toggleEditing(); #expect(mac.page == .overview && mac.isEditing)
}
