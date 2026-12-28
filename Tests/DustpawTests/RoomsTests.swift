import Foundation
import Testing
@testable import Dustpaw

private let home = URL(fileURLWithPath: "/Users/ada"), now = Date(timeIntervalSince1970: 1_798_000_000), MB = 1_000_000
private func file(_ path: String, _ mb: Int, days: Double = 1, _ kind: FileKind = .documents) -> FileItem {
    var one = FileItem(path: "/Users/ada/" + path, size: mb * MB, length: mb * MB, changed: now - days * 86400, kind: kind, inode: 1, isPackage: false, isHidden: path.contains("/.") || path.hasPrefix("."))
    one.used = one.changed
    return one
}
private func piece(_ path: String, _ kind: Piece.Kind, _ mb: Int) -> Piece { Piece(path: path.hasPrefix("/") ? path : "/Users/ada/" + path, kind: kind, bytes: mb * MB, changed: now) }
private func leftover(_ kind: Leftover.Kind, _ path: String, _ mb: Int, _ state: Block.State) -> Leftover {
    var one = Leftover(kind: kind, path: path.hasPrefix("/") ? path : "/Users/ada/" + path, name: (path as NSString).lastPathComponent, root: path, owner: .tool(.claude), bytes: mb * MB)
    one.state = state
    return one
}
private func draw(_ files: [FileItem] = [], apps: [AppItem] = [], pieces: [Piece] = [], leftovers: [Leftover] = [], names: [String: String] = [:], held: [String: Int] = [:]) -> RoomMap {
    RoomMap(files, apps, DevBlocks.things(leftovers, [], [], [], sizes: [:], owners: [:]), pieces, leftovers: leftovers, names: names, held: held, home: home, now: now)
}
private extension RoomMap { var sizes: [String: Int] { Dictionary(uniqueKeysWithValues: root.parts.map { ($0.id, $0.bytes / MB) }) } }

@Test func eachPlaceHasItsRoom() {
    let places: [(String, Room)] = [("Movies/trip.mov", .movies), ("Documents/a/b.pdf", .documents), ("Downloads/x.zip", .downloads), ("Desktop/x.png", .desktop), ("Games/save.dat", .home), ("film.mov", .home), (".npm/x", .tools),
                         ("Library/Caches/com.example.app", .caches), ("Library/Application Support/Notes", .appData), ("Library/Developer/Xcode", .tools), ("/private/tmp/claude-501/shop", .temporary), ("/private/var/folders/ab/cd/T/x", .temporary), ("/private/var/folders/ab/cd/C/x", .caches), ("/opt/homebrew/Cellar/jq", .homebrew), ("/usr/local/bin/tool", .tools)]
    for (path, room) in places {
        #expect(Room(path.hasPrefix("/") ? path : "/Users/ada/" + path, home: home) == room, "\(path)")
    }
    // Wherever it is, as long as the Finder shows it.
    #expect(Room("/Users/ada/Documents/shop-app", home: home, isProject: true) == .code && Room("/Users/ada/.codex/worktrees/1", home: home, isProject: true) == .tools && Room("/private/tmp/shop", home: home, isProject: true) == .temporary)
}

@Test func eachByteIsInOneRoomOnly() {
    let map = draw([file("Movies/trip.mov", 100, days: 500, .videos), file("Documents/report.pdf", 5), file("shop-app/film.mov", 50, .videos), file(".cache/model.bin", 70), file("Documents/thesis/.git/pack", 9)],
                   apps: [AppItem(path: "/Applications/Notes.app", version: "1", size: 30 * MB, changed: now, opened: now, needsPassword: false)],
                   pieces: [piece("shop-app", .project, 60), piece("shop-app/node_modules", .build, 40), piece("old-app", .project, 7), piece("old-app/dist", .build, 3), piece("Documents/thesis", .project, 11), piece(".cache", .tool, 90), piece("Movies/trip.mov", .file, 100),
                            piece("Library/Application Support/Notes", .appData, 20), piece("Library/Caches/com.example.notes", .cache, 8), piece("/private/tmp/claude-501/shop/1", .temporary, 10), piece("/private/tmp/claude-501/shop/1/copy", .project, 15), piece("/private/tmp/other", .temporary, 2)],
                   leftovers: [leftover(.project, "shop-app", 60, .inUse), leftover(.build, "shop-app/node_modules", 40, .unused), leftover(.project, "old-app", 10, .unused), leftover(.temporary, "/private/tmp/claude-501/shop/1", 25, .unused)],
                   held: ["/Users/ada/.cache/talks/one.jsonl": 6 * MB])
    // Code: 60, 40, 10 and 11.
    let sizes: [String: Int] = ["Movies": 100, "Documents": 5, "Applications": 30, "Code": 121, "AI and tools": 84, "App data": 20, "Caches": 8, "Temporary": 27]
    #expect(map.sizes == sizes)
    #expect(map.root.bytes == map.root.parts.reduce(0) { $0 + $1.bytes })
    #expect(map.root.parts.map(\.id) == ["Movies", "Applications", "Documents", "Code", "App data", "Temporary", "AI and tools", "Caches"], "in the order of the map, and none that is empty")
    // Blue: not opened for 6 months, or no longer used. Nobody knows about what apps keep.
    let unused = map.root.sizes[.unused], kept = map.block(.appData)?.sizes[.unknown]
    #expect(unused == 175 * MB)
    #expect(kept == 20 * MB)
    #expect(map.block(.movies)?.isPersonal == true && map.block(.code)?.isPersonal == false)
}

@Test func roomsNeverMove() {
    let all = Set(Room.allCases), small = Floor(all, in: CGSize(width: 470, height: 510)), large = Floor(all, in: CGSize(width: 900, height: 800))
    for floor in [small, large] {
        #expect(floor.rooms.count == all.count)
        for (room, frame) in floor.rooms {
            #expect(floor.blocks[room.isHidden ? 1 : 0].contains(frame) && frame.width > 50 && frame.height > 30, "\(room) \(frame)")
            for (other, its) in floor.rooms where other != room { #expect(!frame.intersects(its), "\(room) \(other)") }
        }
        #expect(!floor.blocks[0].intersects(floor.blocks[1]))
    }
    func order(_ floor: Floor) -> [Room] { Room.allCases.filter { floor.rooms[$0] != nil }.sorted { (floor.rooms[$0]!.minX, floor.rooms[$0]!.minY) < (floor.rooms[$1]!.minX, floor.rooms[$1]!.minY) } }
    #expect(order(small) == order(large))
    // One that is empty leaves its place to the ones next to it.
    let without = Floor(all.subtracting([.pictures, .home]), in: CGSize(width: 900, height: 800))
    #expect(without.rooms[.pictures] == nil)
    #expect(without.rooms[.documents]!.maxX == large.rooms[.pictures]!.maxX)
    #expect(without.rooms[.movies]!.width == large.rooms[.movies]!.width)
    let ways: [(Room?, Shelf.Arrow, Room?)] = [(.movies, .right, .applications), (.documents, .down, .code), (.appData, .up, .home), (.home, .up, .movies), (.macOS, .down, nil), (nil, .down, .movies)]
    for (from, arrow, to) in ways { #expect(large.next(from: from, arrow) == to) }
}

@Test func aRoomGrewOnlyAfterTwoReadings() throws {
    func map(_ mb: Int) -> RoomMap { draw([file("Movies/trip.mov", mb, .videos)]) }
    var days = MapDays()
    #expect(days.grown(.movies, map(500), now: now) == nil)
    days.keep(map(500), on: now)
    #expect(days.grown(.movies, map(900), now: now) == nil, "the same day")
    #expect(days.grown(.movies, map(900), now: now + 86400)?.bytes == 400 * MB)
    #expect(days.grown(.movies, map(550), now: now + 86400) == nil, "too little to say")
    #expect(days.grown(.music, map(900), now: now + 86400) == nil)
    // A week ago says more than yesterday.
    days.keep(map(700), on: now + 9 * 86400)
    let later = days.grown(.movies, map(900), now: now + 10 * 86400)
    #expect(later?.bytes == 400 * MB)
    #expect(Calendar.current.isDate(later?.since ?? .distantPast, inSameDayAs: now))
    let kept = try JSONDecoder().decode(MapDays.self, from: JSONEncoder().encode(days))
    #expect(kept == days)
}

@Test func findingOnTheMap() {
    let map = draw([file("Movies/Lisbon.mov", 100, .videos), file("Documents/lisbon notes.pdf", 5)], pieces: [piece("Library/Application Support/Lisbon Maps", .appData, 20)], leftovers: [leftover(.project, "trips", 10, .inUse), leftover(.copy, "trips/.claude/worktrees/menu", 4, .unused)], names: ["/Users/ada/trips": "trips", "/Users/ada/trips/.claude/worktrees/menu": "trips"])
    let lisbon = map.find("LISBON"), trips: [String?] = map.find("trip").map(\.part), places: [Room] = lisbon.map(\.room)
    #expect(lisbon.map(\.name) == ["Lisbon.mov", "Lisbon Maps", "lisbon notes.pdf"], "the biggest first")
    #expect(places == [.movies, .appData, .documents])
    #expect(trips == [nil, "menu"])
    #expect(map.find("movies").first?.id == "Movies")
    #expect(map.find(" ").isEmpty)
    // Straight to the list that holds it.
    let trail = map.root.trail(to: "/Users/ada/Movies/Lisbon.mov")
    #expect(trail?.first == "Movies")
    #expect(map.root.way(trail ?? []).last?.things == ["/Users/ada/Movies/Lisbon.mov"])
    #expect(map.root.trail(to: "/gone") == nil)
}

/// What another page lists is a door to it, never a second list.
@Test func aDoorLeadsToThePageThatListsIt() {
    let things = [leftover(.project, "shop-app", 60, .inUse), leftover(.temporary, "/private/tmp/claude-501/shop/1", 9, .unused)]
    let map = draw([file("Movies/trip.mov", 100, days: 500, .videos)], pieces: [piece(".models", .tool, 14), piece("Library/Application Support/Notes", .appData, 20), piece("shop-app", .project, 60)], leftovers: things)
    let doors: [Room] = Room.allCases.filter { $0.door != nil }
    #expect(doors == [.code, .temporary, .tools, .caches, .homebrew])
    #expect(map.sizes == ["Movies": 100, "Code": 60, "Temporary": 9, "AI and tools": 14, "App data": 20], "a door says what is behind it")
    #expect(map.inside.parts.map(\.id) == ["Movies", "App data", "AI and tools"], "and opens nothing here, but what no other page lists")
    let folders = map.inside.opened(["AI and tools"])
    #expect(folders == ["AI and tools", RoomMap.folders])
    #expect(map.inside.steps(folders) == [[]], "one step back is the page of the places")
    // The ways exist on the other page.
    let tool = DevBlocks.Thing(id: "jq", bytes: 1, state: .inUse, owner: .unknown, family: .tools, group: .init(.tools, "Homebrew", "Homebrew", "tool", .terminalMenu, ""))
    let dev = DevBlocks.tree(DevBlocks.things(things, [], [], [], sizes: [:], owners: [:]) + [tool], .family)
    for room in doors { if let door = room.door, door.page == .dev { #expect(dev.way(door.trail).count == door.trail.count + 1, "\(room)") } }
}

/// One thing, one page: listed here, or behind a door that leads to it. No list opens empty.
@Test func eachThingIsOnOnePageOnly() {
    let kinds: [(Leftover.Kind, Block.State)] = [(.copy, .unused), (.project, .unused), (.project, .unknown), (.project, .inUse), (.build, .unused), (.temporary, .unused)]
    let places = ["work", "Library/Application Support/Agent", "Library/Caches/agent", ".agent", "/private/tmp/agent"]
    let leftovers = places.flatMap { place in kinds.enumerated().map { leftover($1.0, "\(place)/\($0)", 2, $1.1) } }
    let tool = DevBlocks.Thing(id: "/Users/ada/go/bin/serve", bytes: 3 * MB, state: .inUse, owner: .unknown, family: .tools, group: .init(.tools, "Go", "Go", "tool", .terminalMenu, ""))
    let things = DevBlocks.things(leftovers, [], [], [], sizes: [:], owners: [:]) + [tool], dev = DevBlocks.tree(things, .family)
    let files = [file("Movies/trip.mov", 100, .videos), file("go/bin/serve", 3), file("go/notes.pdf", 4), file("work/1/film.mov", 1, .videos)]
    let apps = [AppItem(path: "/Applications/Notes.app", version: "1", size: 30 * MB, changed: now, opened: now, needsPassword: false)]
    let pieces = [piece("Library/Application Support/Notes", .appData, 20), piece("Library/Caches/com.example.notes", .cache, 8), piece(".models", .tool, 14), piece("/private/tmp/other", .temporary, 5), piece("other-app", .project, 6)] + leftovers.map { Piece(path: $0.path, kind: .project, bytes: $0.bytes, changed: now) }
    let map = RoomMap(files, apps, things, pieces, leftovers: leftovers, held: [tool.id: tool.bytes], home: home, now: now)

    func lists(_ block: Block) -> [Block] { block.door != nil ? [] : block.parts.isEmpty ? [block] : block.parts.flatMap(lists) }
    func all(_ block: Block) -> [String] { block.parts.isEmpty ? block.things : block.parts.flatMap(all) }
    let here = lists(map.inside)
    for list in here {
        let known = list.id == RoomMap.folders ? pieces.map(\.path) : list.id == FileBlocks.apps ? apps.map(\.path) : files.map(\.path)
        #expect(!list.things.isEmpty && Set(known).isSuperset(of: list.things), "\(list.name) opens on an empty list")
    }
    let twice = Dictionary(grouping: here.flatMap(\.things) + all(dev)) { $0 }.filter { $1.count > 1 }.keys.sorted()
    #expect(twice.isEmpty, "on two pages")

    // In App data, each door leads to the block that lists the same things.
    let room = map.inside.way([Room.appData.rawValue]).last!, doors = room.parts.filter { $0.door != nil }
    #expect(doors.count == kinds.count && room.parts.count == kinds.count + 1, "and only the folders open here")
    let said: Bool = doors.allSatisfy { spoken($0, DevBlocks.words).hasSuffix("opens AI and dev") }
    #expect(said)
    for block in doors {
        let door = block.door!, there = dev.way(door.trail)
        #expect(door.page == .dev && there.count == door.trail.count + 1, "\(block.name)")
        #expect(Set(all(there.last!)).isSuperset(of: all(block)), "\(block.name)")
        #expect(map.inside.way([room.id, block.id]).count == 2, "nothing of it opens here")
    }
    #expect(map.sizes["App data"] == 32, "with what is behind its doors")
    #expect(map.sizes["Home folder"] == 4 && map.sizes["AI and tools"] == 29, "a tool is weighed once")
}

@MainActor @Test func aBlockOfAppDataLeadsOutAndBack() {
    let copy = "/Users/ada/Library/Application Support/Agent/worktrees/menu", things = [leftover(.copy, "Library/Application Support/Agent/worktrees/menu", 4, .unused), leftover(.project, "trips", 10, .inUse)]
    let map = draw(pieces: [piece("Library/Application Support/Notes", .appData, 20)], leftovers: things, names: [copy: "trips"]), dev = DevBlocks.tree(DevBlocks.things(things, [], [], [], sizes: [:], owners: [:]), .family)
    // Two blocks: the page of the place, never straight through a door.
    #expect(map.inside.opened(["App data"]) == ["App data"])
    let alone = draw(leftovers: things)
    #expect(alone.inside.opened(["App data"]) == ["App data"])
    // The search finds it, on the page that lists it.
    #expect(map.find("trips").map(\.id) == [copy])
    #expect(map.inside.trail(to: copy) == nil)
    let trail = dev.trail(to: copy)
    let door = map.inside.way(["App data"]).last!.parts.first { $0.door != nil }!.door!
    #expect(dev.reached(door.trail) == trail, "copies of one project only: straight to them")
    #expect(dev.reached(["Projects", "gone"]) == ["Projects"] && dev.reached([]).isEmpty)
    let model = Model(file: FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), mole: nil)
    model.go(.files); model.open(["App data"]); model.visit(door.page, dev.reached(door.trail))
    #expect(model.page == .dev && model.trail == trail)
    model.goBack(dev)
    #expect(model.page == .files && model.trail == ["App data"])
}

/// From the disk to the page, and to the file that remembers.
@MainActor @Test func theMapComesFromWhatIsRead() async throws {
    let home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "map-\(UUID())"), file = home.appending(path: "kept/map.json")
    defer { try? FileManager.default.removeItem(at: home) }
    for path in ["Movies/a.mov", "Library/Application Support/Notes/store.db"] {
        let url = home.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 2_000_000).write(to: url)
    }
    let files = FilesModel(home: home, places: [Place(folder: home.appending(path: "Library/Application Support"), kind: .appData)]), ai = AIModel(home: home, root: home), rooms = MapModel(file: file)
    func wait(_ isDone: () -> Bool) async throws { for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) } }
    files.open()
    try await wait { files.hidden != nil && files.apps != nil }
    // As the page does.
    ai.open(files.scan!.pieces + files.hidden!.pieces)
    try await wait { ai.date != nil && !ai.isReading }
    rooms.draw(files, ai)
    try await wait { FileManager.default.fileExists(atPath: file.path) }
    #expect(rooms.map?.root.parts.map(\.id) == ["Movies", "App data"])
    #expect(rooms.days == MapModel(file: file).days)
    #expect(rooms.days != MapDays())
    rooms.search = "note"
    try await wait { rooms.found != nil }
    #expect(rooms.found?.map(\.name) == ["Notes"])
}

/// From the click on Files to the last figure, no room changes place.
@MainActor @Test func theRoomsAreThereBeforeTheyAreRead() async throws {
    let home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "map-\(UUID())"), file = home.appending(path: "kept/map.json")
    defer { try? FileManager.default.removeItem(at: home) }
    let movie = home.appending(path: "Movies/a.mov")
    try FileManager.default.createDirectory(at: movie.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 1, count: 2_000_000).write(to: movie)
    let files = FilesModel(home: home), ai = AIModel(home: home, root: home), rooms = MapModel(file: file), before = rooms.places
    func wait(_ isDone: () -> Bool) async throws { for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) } }
    #expect(rooms.map == nil && before.isSuperset(of: Room.allCases.filter { !$0.isHidden }), "nothing was ever read: any room may come")
    files.open()
    try await wait { files.hidden != nil && files.apps != nil }
    rooms.draw(files, ai)
    try await wait { rooms.map != nil }
    #expect(rooms.places == before && !rooms.isRead && rooms.first == .movies)
    rooms.tidy()
    #expect(rooms.places == before, "the others may still come")
    ai.open(files.scan!.pieces + files.hidden!.pieces)
    try await wait { ai.date != nil && !ai.isReading }
    rooms.draw(files, ai)
    try await wait { FileManager.default.fileExists(atPath: file.path) }
    #expect(rooms.places == before && rooms.isRead, "an empty one does not leave under the eyes")
    rooms.tidy()
    #expect(rooms.places == [.movies])
    #expect(MapModel(file: file).places == [.movies], "the next time starts with the rooms of this one")
}
