import Foundation
import Testing
@testable import Dustpaw

private func board(_ tiles: (WidgetKind, Int)...) -> Board { Board(tiles: tiles.map { .init(widget: $0.0, size: $0.1) }) }
/// Six medium cards, two on each row.
private let six = board((.processor, 2), (.memory, 2), (.disk, 2), (.network, 2), (.battery, 2), (.processes, 2))
private func place(_ board: Board, _ widget: WidgetKind) -> [Int]? { board.places[widget].map { [$0.row, $0.column, $0.size] } }

@Test func theFirstBoardIsFullOnEveryMac() {
    let first = Board.standard { _ in true }
    #expect(first == board((.age, 1), (.disk, 2), (.battery, 1), (.appMemory, 2), (.memory, 2), (.temperature, 1), (.processor, 2), (.uptime, 1)))
    #expect([.age, .disk, .battery, .temperature, .processor, .uptime].map { place(first, $0) } == [[0, 0, 1], [0, 1, 2], [0, 3, 1], [2, 0, 1], [2, 1, 2], [2, 3, 1]])
    // What a Mac has nothing for never leaves a hole.
    for missing: Set<WidgetKind> in [[], [.temperature], [.battery, .age], [.battery, .age, .temperature]] {
        let board = Board.standard { !missing.contains($0) }
        #expect(board.tiles.reduce(0) { $0 + $1.size } == 12 && board.places.count == board.tiles.count && missing.isDisjoint(with: board.tiles.map(\.widget)), "\(missing)")
        // These two read folders, and macOS would ask for access on the first launch.
        #expect(board.rank(of: .category) == nil && board.rank(of: .sources) == nil)
    }
}

@Test func aSmallWidgetFillsTheGapBeforeIt() {
    let mixed = board((.processor, 1), (.memory, 2), (.disk, 2), (.uptime, 1))
    #expect(place(mixed, .memory) == [0, 1, 2] && place(mixed, .disk) == [1, 0, 2] && place(mixed, .uptime) == [0, 3, 1])
}

@Test func twelvePlacesAlwaysFit() {
    // Every order of small and medium widgets: enough places means a place for each.
    func check(_ sizes: [Int]) {
        let list = Board(tiles: zip(WidgetKind.allCases, sizes).map { .init(widget: $0, size: $1) })
        #expect(list.places.count == sizes.count, "\(sizes)")
        for size in 1...2 where sizes.count < 12 && sizes.reduce(size, +) <= 12 { check(sizes + [size]) }
    }
    check([])
}

@Test func addingRemovingAndResizing() throws {
    #expect(six.adding(.uptime) == nil, "full")
    let roomy = six.removing(.network)
    #expect(roomy.adding(.memory) == nil, "never twice")
    let more = try #require(roomy.adding(.uptime))
    #expect(place(more, .uptime) == [2, 2, 1] && more.resizing(.uptime, to: 2) == nil)
    #expect(try #require(six.resizing(.memory, to: 1)).adding(.graphics) != nil)
    #expect(try #require(more.adding(.graphics)).resizing(.graphics, to: 2) == nil, "no room to grow")
}

@Test func aResizedWidgetStaysNearItsPlace() throws {
    // In the last column, it grows to the left and sends its neighbour away, not itself to the next row.
    let row = board((.processor, 1), (.memory, 1), (.disk, 1), (.battery, 1))
    #expect(place(try #require(row.resizing(.battery, to: 2)), .battery) == [0, 2, 2])
    #expect(place(try #require(row.resizing(.memory, to: 2)), .memory) == [0, 1, 2])
    let smaller = try #require(six.resizing(.network, to: 1))
    #expect(place(smaller, .network) == [1, 2, 1] && smaller.resizing(.network, to: 1) == nil)
    #expect(place(try #require(smaller.resizing(.network, to: 2)), .network) == [1, 2, 2])
}

@Test func aPulledCornerFollowsThenResists() {
    func pull(_ width: Double, canGrow: Bool = true) -> (width: Double, size: Int) { Board.stretch(to: width, small: 200, medium: 412, canGrow: canGrow) }
    #expect([200, 250, 305, 307, 412].map { pull($0).width } == [200, 250, 305, 307, 412], "under the pointer")
    #expect([100, 200, 305, 307, 412, 900].map { pull($0).size } == [1, 1, 1, 2, 2, 2], "the nearest size, both ways")
    #expect((412.01...430).contains(pull(900).width) && (182...199.99).contains(pull(20).width))
    #expect(pull(412, canGrow: false).size == 1 && (200.01...218).contains(pull(412, canGrow: false).width), "a full board")
}

@Test func aDroppedWidgetTakesTheNearestPlace() {
    // Barely lifted, nothing moves.
    let memory = six.tiles[1]
    #expect(six.dropping(memory, at: CGPoint(x: 3.1, y: 0.6)).board == six)
    let moved = six.dropping(memory, at: CGPoint(x: 1, y: 2.4))
    #expect(place(moved.board, .memory) == [2, 0, 2] && moved.out.isEmpty && moved.board.tiles.count == 6)
    // Past the edges, the nearest place still counts.
    #expect(place(six.dropping(memory, at: CGPoint(x: 40, y: 40)).board, .memory) == [2, 2, 2])
}

@Test func onAFullBoardTheNearestWidgetsGiveWay() {
    let one = six.dropping(.init(widget: .uptime, size: 1), at: CGPoint(x: 2.5, y: 1.5))
    #expect(one.out == [.network] && place(one.board, .uptime) == [1, 2, 1] && one.board.fits)
    let small = Board(tiles: WidgetKind.allCases.prefix(12).map { .init(widget: $0, size: 1) })
    let two = small.dropping(.init(widget: .cleanup, size: 2), at: CGPoint(x: 1, y: 0.5))
    #expect(Set(two.out) == [.processor, .memory] && place(two.board, .cleanup) == [0, 0, 2] && two.board.places.count == 11)
}

@Test func theArrowsMoveOneStep() throws {
    #expect(try #require(six.moving(.memory, by: -1)).tiles.first?.widget == .memory)
    #expect(six.moving(.processor, by: -1) == nil && six.moving(.processes, by: 1) == nil)
    #expect(place(try #require(six.moving(.memory, rows: 1)), .memory) == [1, 2, 2])
    #expect(six.moving(.memory, rows: -1) == nil)
    // Uptime fills the gap in the first row: one step back in the list alone would not show.
    let mixed = board((.processor, 2), (.memory, 1), (.disk, 2), (.uptime, 1))
    #expect(place(try #require(mixed.moving(.uptime, by: -1)), .uptime) == [0, 2, 1])
}

@Test func aSavedBoardComesBack() {
    #expect(Board(saved: six.saved) == six)
    #expect(Board(saved: []) == Board(tiles: []), "everything was removed on purpose")
    #expect(Board(saved: ["{}", "memory", "memory 7"]) == nil)
    #expect(Board(saved: ["memory 1", "hologram 2", "memory 2", "uptime 2", "disk 2"]) == board((.memory, 1), (.disk, 2)))
    #expect(Board(saved: WidgetKind.allCases.map { "\($0.rawValue) 2" })?.tiles.count == 6, "too many: the first ones stay")
}

@Test func onlyRealTemperaturesCount() {
    let heat = Sensors.heat([("PMU tdie1", 41.2), ("PMU tdie2", 46.8), ("PMU tdie3", -22), ("PMU2 tdie1", 90), ("NAND CH0 temp", 40), ("gas gauge battery", 400)])
    #expect(heat == .init(chip: 46.8, storage: 40, battery: nil))
    #expect(Sensors.heat([("NAND CH0 temp", 40)]) == nil && Sensors.heat([]) == nil)
}

@Test func anAppCountsAllItsProcesses() {
    let apps = Sensors.apps([("/Applications/Web.app/Contents/MacOS/Web", 100), ("/usr/libexec/helperd", 250), ("/Applications/Web.app/Contents/Frameworks/Web Helper.app/Contents/MacOS/Web Helper", 200), ("", 900)])
    #expect(apps == [.init(name: "Web", bytes: 300, path: "/Applications/Web.app"), .init(name: "helperd", bytes: 250, path: nil)], "its icon is the one of the outer app")
}

@Test func thisMacAnswers() async {
    let reading = Sensors.read(Set(WidgetKind.allCases))
    #expect(!reading.apps.isEmpty)
    // A Mac without sensors, or a virtual one, says nothing: that is fine too.
    if let heat = reading.heat { #expect((1...129).contains(heat.chip)) }
    if let graphics = reading.graphics { #expect((0...100).contains(graphics)) }
    #expect(Sensors.read([]).apps.isEmpty)
    let storage = await Storage.read(FileManager.default.temporaryDirectory.appending(path: "nobody"))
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

@MainActor @Test func theFoldersAreReadOnlyForAWidgetOnTheBoard() async throws {
    let home = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    for (name, size) in ["a.txt": 5000, "b.JPG": 9000, "c.mp3": 5000, "d.mov": 5000, ".secret": 90_000] { try Data(repeating: 1, count: size).write(to: home.appending(path: name)) }
    let files = FilesModel(home: home) { _ in Storage(sources: [:], shares: [:]) }
    await files.weigh(isWhole: false)
    let first = try #require(files.storage?.date)
    #expect(files.scan == nil)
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
    #expect(first.isStandard && standard.rank(of: .disk) == 0 && standard.rank(of: .network) == nil && standard.places.count == 7)
    first.arrange(first.board.removing(.memory))
    let second = model(defaults)
    try await second.take(snapshot())
    #expect(second.board == standard.removing(.memory) && !second.isStandard && second.library.contains(.memory))
    second.restoreBoard()
    let third = model(defaults)
    try await third.take(snapshot())
    #expect(third.board == standard)
    // Arranged with an earlier version: a new first board changes nothing.
    defaults.set(six.saved, forKey: "widgets")
    let fourth = model(defaults)
    try await fourth.take(snapshot())
    #expect(fourth.board == six)
}

@MainActor @Test func aWidgetWithoutDataStepsAside() async throws {
    let defaults = try #require(UserDefaults(suiteName: "test-\(UUID())"))
    defaults.set(["memory 2", "temperature 1", "battery 2", "uptime 1"], forKey: "widgets")
    let cold = model(defaults)
    try await cold.take(snapshot(battery: false))
    #expect(cold.board.tiles.map(\.widget) == [.memory] && !cold.library.contains(.temperature) && !cold.library.contains(.battery))
    // Hidden, not forgotten: they come back at the same rank.
    cold.arrange(try #require(cold.board.adding(.processor)))
    let warm = model(defaults, heat: .init(chip: 46, storage: nil, battery: nil))
    try await warm.take(snapshot(#","uptime":"1h 2m""#))
    #expect(warm.board.tiles.map(\.widget) == [.memory, .temperature, .battery, .uptime, .processor] && warm.heat.count == 1)
    // Their room is taken: they go to the library.
    try await cold.take(snapshot(battery: false))
    cold.arrange(Board(tiles: [.processor, .memory, .disk, .network, .processes, .cleanup].map { .init(widget: $0, size: 2) }))
    let full = model(defaults, heat: .init(chip: 46, storage: nil, battery: nil))
    try await full.take(snapshot())
    #expect(full.board.tiles.count == 6 && full.library.contains(.temperature) && full.library.contains(.battery))
}

@MainActor @Test func theFirstLineIsNotTheWholeMac() async throws {
    let defaults = try #require(UserDefaults(suiteName: "test-\(UUID())")), mac = model(defaults)
    let line = #"{"hardware":{"model":"MacBook Air","cpu_model":"Apple M4"},"health_score":90,"cpu":{"usage":3.5,"load1":1.2,"logical_cpu":10},"memory":{"used":1,"total":2,"used_percent":50,"swap_used":0,"pressure":"normal"},"disks":[{"used":1,"total":2,"used_percent":50,"external":false}],"uptime":"3d 4h""#
    let laptop = try Snapshot.decode(line + "}"), whole = try Snapshot.decode(line + #","batteries":[{"percent":78,"status":"discharging","time_left":"6:42","capacity":96,"cycle_count":97}]}"#)
    await mac.take(laptop, isFirst: true)
    let early = mac.board
    #expect(early.rank(of: .age) == 0 && early.rank(of: .battery) == 2 && !mac.isComplete, "the battery keeps its place")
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
