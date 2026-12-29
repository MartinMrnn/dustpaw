import AppKit
import SwiftUI
import Testing
@testable import Dustpaw

@Test func whatIsBeingReadKeepsItsPlace() {
    var coming = Block(id: "b", name: "B", things: []); coming.isComing = true
    let root = Block(id: "root", name: "Root", parts: [Block(id: "a", name: "A", things: [("1", 10, .unused)]), coming, Block(id: "gone", name: "Gone", things: []), Block(id: "c", name: "C", things: [("2", 5, .inUse)])])
    #expect(root.parts.map(\.id) == ["a", "b", "c"] && root.bytes == 15, "one that is read and empty leaves")
    let shelf = Shelf(of: root, in: CGSize(width: 700, height: 500)), middle = shelf.columns[1].frame
    #expect(shelf.columns.count == 3 && shelf.columns[1].bars.isEmpty && shelf.aim(at: CGPoint(x: middle.midX, y: middle.midY)) == nil)
    #expect(shelf.next(from: Aim(block: "a"), .right)?.block == "c" && root.way(["b"]).count == 1, "nothing to open yet")
}

@MainActor @Test func theTypesAreThereFromTheStart() async throws {
    let home = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())")
    try FileManager.default.createDirectory(at: home.appending(path: ".claude/skills/voice"), withIntermediateDirectories: true)
    try Data("---\ndescription: x\n---".utf8).write(to: home.appending(path: ".claude/skills/voice/SKILL.md"))
    defer { try? FileManager.default.removeItem(at: home) }
    let ai = AIModel(home: home, root: home)
    #expect(ai.blocks == nil)
    ai.open([])
    #expect(ai.blocks?.parts.map(\.name) == DevBlocks.Family.allCases.map(\.rawValue) && ai.blocks?.parts.allSatisfy(\.isComing) == true)
    ai.lens = .owner
    #expect(ai.blocks?.parts.map(\.isComing) == [true], "nobody knows who yet")
    ai.lens = .family
    for _ in 0..<100 where ai.date == nil { try await Task.sleep(for: .milliseconds(50)) }
    #expect(ai.blocks?.parts.map(\.name) == ["Skills and connectors"] && ai.blocks?.parts.contains(where: \.isComing) == false, "what is not on this Mac goes away")
}

private let home = URL(fileURLWithPath: "/home"), long = Date.now - 800 * 86400
private func leaf(_ name: String, _ unused: Int = 0, _ inUse: Int = 0) -> Block {
    Block(id: name, name: name, things: [("\(name)/a", unused, Block.State.unused), ("\(name)/b", inUse, .inUse)].filter { $0.1 > 0 })
}
private func file(_ path: String, _ size: Int = 10, used: Date = .now, _ kind: FileKind = .videos, from origin: Origin? = nil) -> FileItem {
    FileItem(path: "/home/" + path, size: size, length: size, changed: used, used: used, origin: origin, kind: kind, inode: 1, isPackage: false, isHidden: path.contains(".tool"))
}

@Test func aPageHasTwelveBlocksAndTheRest() {
    let root = Block(id: "", name: "", parts: (0..<30).map { leaf("b\($0)", 100 - $0) })
    let shown = root.shown(12)
    #expect(shown.count == 12 && shown.last?.name == "19 others" && shown.reduce(0) { $0 + $1.bytes } == root.bytes)
    #expect(root.way([shown.last!.id]).last?.parts.count == 19, "the rest opens too")
    #expect(root.shown(6).last?.name == "25 others" && root.way([shown.last!.id, "b20"]).last?.name == "b20", "whatever the size of the window")
    #expect(root.shown(30).count == 30 && Shelf.most(in: 5000) == 12 && Shelf.most(in: 676) == 6)
}

@Test func aPageWithASingleBlockIsSkippedBothWays() {
    let root = Block(id: "", name: "", parts: [Block(id: "one", name: "one", parts: [Block(id: "alone", name: "alone", parts: [leaf("x", 1), leaf("y", 2)])]), leaf("two", 3)])
    #expect(root.opened(["one"]) == ["one", "alone"] && root.opened(["two"]) == ["two"])
    #expect(root.steps(["one", "alone", "x"]) == [[], ["one", "alone"]] && root.steps(["one", "alone"]) == [[]] && root.steps([]).isEmpty)
    #expect(root.parts.first { $0.id == "one" }?.steps(["alone"]) == [[]], "the first page is always one to go back to")
    #expect(root.way(["one", "gone", "x"]).map(\.name) == ["", "one"], "it stops where the way is gone")
}

@Test func aColumnSaysHowMuchIsInEachColour() {
    let block = Block(id: "v", name: "Videos", noun: "video", parts: [leaf("a", 50, 5), leaf("b", 40), leaf("c", 30), leaf("d", 20), leaf("e", 10, 6)])
    #expect(block.bytes == 161 && block.sizes == [.unused: 150, .inUse: 11] && block.line == "7 videos.")
    #expect(block.slices(.unused).map(\.name) == ["a", "b", "c", "2 others"] && block.slices(.unused).reduce(0) { $0 + $1.bytes } == 150)
    #expect(block.slices(.inUse).map(\.name) == ["e", "a"] && block.slices(.unknown).isEmpty)
    #expect(leaf("a", 50, 5).slices(.unused).map(\.name) == ["1 file"])
}

@Test(arguments: [CGSize(width: 676, height: 500), CGSize(width: 816, height: 320)]) func theBiggestBlockFillsItsColumn(size: CGSize) throws {
    let many = Block(id: "m", name: "m", parts: (0..<9).map { leaf("p\($0)", 5, 3) }), shelf = Shelf([leaf("big", 900, 100), many, leaf("tiny", 0, 1)], in: size)
    for column in shelf.columns {
        let top = column.labels[0].y, bottom = try #require(column.bars.last).frame.maxY
        #expect(top >= Shelf.head - 0.01 && abs(bottom - (size.height - Shelf.inset)) < 0.01, "\(column.id) \(top) \(bottom)")
        #expect(column.bars.allSatisfy { $0.frame.height >= 3 } && zip(column.bars, column.bars.dropFirst()).allSatisfy { $0.frame.maxY < $1.frame.minY })
        #expect(column.frame.maxX <= size.width + 0.01)
    }
    #expect(shelf.columns.map { $0.labels[0].y }.min()! < Shelf.head + 1)
    // The pointer finds what is drawn there.
    for column in shelf.columns { for index in column.bars.indices {
        let aim = Aim(block: column.id, slice: index), frame = try #require(shelf.frame(of: aim))
        #expect(shelf.aim(at: CGPoint(x: frame.midX, y: frame.midY)) == aim)
    } }
    #expect(shelf.aim(at: CGPoint(x: 20, y: 20)) == Aim(block: "big") && shelf.aim(at: CGPoint(x: shelf.columns[0].frame.maxX + 5, y: 20)) == nil)
    #expect(shelf.frame(of: ["m", "p0"][...]) == shelf.frame(of: Aim(block: "m", slice: 0)) && shelf.frame(of: ["m", "not shown"][...]) == shelf.columns[1].frame)
}

@Test func theArrowsGoEverywhere() {
    let shelf = Shelf([leaf("a", 5, 5), leaf("b", 0, 4)], in: CGSize(width: 600, height: 400))
    var aim = shelf.next(from: nil, .down)
    func go(_ arrow: Shelf.Arrow) -> Aim? { aim = shelf.next(from: aim, arrow); return aim }
    #expect(aim == Aim(block: "a") && go(.down) == Aim(block: "a", slice: 0) && go(.down) == Aim(block: "a", slice: 1) && go(.down) == Aim(block: "a", slice: 1))
    #expect(go(.right) == Aim(block: "b", slice: 0) && go(.right) == Aim(block: "b", slice: 0) && go(.up) == Aim(block: "b") && go(.up) == Aim(block: "b") && go(.left) == Aim(block: "a"))
}

@Test func theCardWaitsThenFollows() {
    var hand = Patience()
    let a = Aim(block: "a"), b = Aim(block: "b"), start = Date.now
    #expect(hand.move(to: a, at: start) == 0.5 && hand.aim == a && !hand.isOpen)
    #expect(hand.move(to: a, at: start + 0.2) == 0.5, "still moving: the wait starts again")
    hand.open()
    #expect(hand.move(to: a, at: start + 1) == nil && hand.isOpen, "inside the same block, it stays")
    #expect(hand.move(to: b, at: start + 2) == 0.1 && !hand.isOpen, "the next one comes at once")
    hand.open(); #expect(hand.move(to: nil, at: start + 3) == nil && !hand.isOpen)
    #expect(hand.move(to: a, at: start + 3.5) == 0.1 && hand.move(to: a, at: start + 3.7) == 0.5, "0.6 s without a card, and it waits again")
    hand.open(); hand.close(at: start + 5); #expect(!hand.isOpen && hand.aim == a, "Escape")
}

@Test func onlyTheWayToThePanelIsPassedOver() {
    /// Every 8 ms, as a mouse does: how many of these points are passed over.
    func passed(_ x: Double, _ y: Double, for seconds: Double) -> Int {
        var dash = Dash(), passed = 0
        for n in 0...Int(seconds / 0.008) {
            let time = Double(n) * 0.008, far = time / seconds
            if dash.move(to: CGPoint(x: x * far, y: 300 + y * far), at: time) { passed += 1 }
        }
        return passed
    }
    #expect(passed(600, 0, for: 0.3) > 30 && passed(400, 300, for: 0.3) > 30, "straight to the panel, or down to its buttons")
    #expect(passed(150, 0, for: 0.4) == 0, "from one place to the next")
    #expect(passed(-600, 0, for: 0.3) == 0 && passed(0, 400, for: 0.2) == 0 && passed(100, 500, for: 0.2) == 0, "away from it")
    var dash = Dash(); _ = dash.move(to: .zero, at: 0)
    let isOnItsWay = dash.move(to: CGPoint(x: 60, y: 0), at: 0.03), isStillOnIt = dash.move(to: CGPoint(x: 61, y: 0), at: 0.2)
    #expect(isOnItsWay && !isStillOnIt, "it stopped")
}

@Test func voiceOverSaysWhatTheColoursSay() {
    let block = Block(id: "p", name: "Projects", parts: [leaf("a", 29_500_000_000, 4_700_000_000)]), words = FileBlocks.words
    #expect(spoken(block, words).replacing("\u{00A0}", with: " ") == "Projects, 34.2 GB, 29.5 GB not opened for 6 months")
    #expect(spoken(leaf("a", 0, 5_000_000), words).replacing("\u{00A0}", with: " ") == "a, 5 MB")
}

@Test func aFileSaysWhereItComesFrom() throws {
    let place = FileManager.default.temporaryDirectory.appending(path: "origin-\(UUID())")
    defer { try? FileManager.default.removeItem(at: place) }
    func origin(_ notes: [String: Any]) throws -> Origin? {
        try Data([1]).write(to: place)
        for (name, value) in notes {
            let data = try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
            #expect(data.withUnsafeBytes { setxattr(place.path, "com.apple.metadata:" + name, $0.baseAddress, data.count, 0, 0) } == 0)
        }
        return Origin(place.path, kind: .documents)
    }
    #expect(try origin([:]) == nil)
    #expect(try origin(["kMDItemWhereFroms": ["https://cdn.example.net/x/film.mov", "https://www.example.com/films"]]) == .site("example.com"), "the page, not the machine behind it")
    #expect(try origin(["kMDItemWhereFroms": ["https://example.org/a.zip", ""]]) == .site("example.org"))
    #expect(try origin(["kMDItemWhereFroms": ["Ada", "message:%3Cx@y%3E"]]) == nil, "the name of a person is not kept")
    #expect(try origin(["kMDItemIsScreenCapture": true]) == .screen)
}

@Test func filesGoByKindThenByWhereTheyComeFrom() throws {
    let items = [file("Movies/a.mov", 50, used: long), file("Movies/b.mov", 20), file("c.mov", 5), file("Desktop/rec.mov", 9, from: .screen), file("Downloads/d.mov", 8, from: .site("example.com")),
                 file("code/shop/assets/e.mov", 7), file("code/note.mov", 6), file("Documents/f.pdf", 30, .documents), file("code/g.ts", 3, .developer), file(".tool/deep/h.bin", 500, used: long, .documents)]
    let apps = [AppItem(path: "/Applications/Old.app", version: nil, size: 60, changed: long, opened: long, needsPassword: false), AppItem(path: "/Applications/New.app", version: nil, size: 10, changed: .now, opened: nil, needsPassword: false),
                AppItem(path: "/Applications/Odd.app", version: nil, size: 1, changed: long, opened: nil, needsPassword: false)]
    let root = FileBlocks.tree(items, apps: apps, home: home)
    #expect(root.parts.map(\.name) == ["Videos", "Apps", "Documents", "Hidden files"], "without the empty ones, the hidden ones last")
    #expect(root.parts[0].parts.map(\.name) == ["Movies", "code", "Screen recordings", "example.com", "Home folder"])
    #expect(root.parts[0].sizes == [.unused: 50, .inUse: 55] && root.parts[0].line == "7 videos.")
    #expect(root.parts[1].sizes == [.unused: 60, .inUse: 10, .unknown: 1] && root.parts[2].bytes == 33)
    #expect(root.parts[3].sizes == [.unknown: 500] && root.parts[3].parts.map(\.name) == [".tool"], "never blue: only the app knows")
    #expect(root.parts[0].parts[0].things == ["/home/Movies/a.mov", "/home/Movies/b.mov"])
}

@Test func onlyTheExtraCopiesWeigh() {
    let copies = [[file("a.mov", 50), file("b/a.mov", 50), file("c/a.mov", 50)], [file("d.mov", 9), file("e.mov", 9)], [file("f.pdf", 20, .documents), file("b/f.pdf", 20, .documents)]].map { group in
        group.map { one in var one = one; one.group = group[0].path; return one }
    }
    let root = FileBlocks.twice(copies)
    #expect(root.parts.map(\.name) == ["Videos", "Documents"] && root.sizes == [.unused: 129] && root.count == 3)
    #expect(root.parts[0].things == ["/home/a.mov", "/home/d.mov"], "one line for each file, the most to win first")
}

@MainActor @Test func largeStartsAt100MB() {
    let files = FilesModel(home: home)
    var scan = HomeScan(); scan.items = [file("a.mov", 100_000_000), file("b.mov", 99_999_999), file(".tool/disk.raw", 900_000_000, .documents)]
    files.scan = scan
    #expect(files.large?.parts.map(\.name) == ["Videos", "Hidden files"])
    #expect(files.large?.bytes == 1_000_000_000)
}

/// The two lines at the end of a scan of Clean.
@MainActor @Test func cleanSaysWhatFilesKnows() {
    let name = "doors-\(UUID())", defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let files = FilesModel(home: home, defaults: defaults)
    func texts() -> [String] { files.doors.map(\.text) }
    func read(_ items: [FileItem]) { var scan = HomeScan(); scan.items = items; files.scan = scan }
    #expect(files.doors.map(\.cut) == [.large, .twice] && files.doors.map(\.name) == ["Large files", "Duplicates"])
    #expect(texts() == ["Files of 100 MB or more", "Files that are there more than once"])
    #expect(files.doors.allSatisfy { $0.bytes == nil } && !files.isAllowed, "looking at them reads nothing")

    read([file("a.mov", 300_000_000, used: .distantPast), file("b.mov", 200_000_000), file("c.mov", 99_999_999)])
    files.copies = [[file("a.mov", 50), file("b/a.mov", 50)]]
    #expect(texts() == ["300\u{00A0}MB not opened for 6 months", "1 file is there more than once"])
    #expect(files.doors.map(\.bytes) == [500_000_000, 50])
    read([file("b.mov", 200_000_000)])
    files.copies = [[file("a.mov", 50), file("b/a.mov", 50)], [file("d.mov", 9), file("e.mov", 9)]]
    #expect(texts() == ["1 file of 100 MB or more", "2 files are there more than once"])

    // They stay, and say so: nothing on the page moves.
    read([]); files.copies = []
    #expect(texts() == ["No file takes 100 MB", "Nothing is there twice"] && files.doors.allSatisfy { $0.bytes == nil })
}

/// Large and Duplicates open with the types of the last time, and the real ones take these places.
@MainActor @Test func theColumnsStayWhereTheyWereAwaited() {
    let name = "types-\(UUID())", defaults = UserDefaults(suiteName: name)!, size = CGSize(width: 900, height: 500)
    defer { defaults.removePersistentDomain(forName: name) }
    let files = FilesModel(home: home, defaults: defaults), first = files.coming(.large)
    #expect(first.parts.count == 5 && first.parts.allSatisfy(\.isComing))
    var scan = HomeScan(); scan.items = [file("a.mov", 100_000_000), file(".tool/disk.raw", 900_000_000, .documents), file("b.jpg", 200_000_000, .photos)]
    files.scan = scan
    let real = files.large!, held = real.placed(like: first)
    #expect(real.parts.map(\.name) == ["Photos", "Videos", "Hidden files"])
    #expect(held.parts.map(\.id) == first.parts.map(\.id) && held.bytes == real.bytes && !held.parts.contains(where: \.isComing))
    #expect(Shelf(of: held, in: size).columns.map(\.frame) == Shelf(of: first, in: size).columns.map(\.frame))
    #expect(FilesModel(home: home, defaults: defaults).coming(.large).parts.map(\.id) == real.parts.map(\.id), "in their final order the next time")
    #expect(files.coming(.twice).parts.count == 5, "each view has its own")
    // One that nobody awaited comes last.
    #expect(real.placed(like: FileBlocks.coming(["Videos"])).parts.map(\.name) == ["Videos", "Photos", "Hidden files"])
}

/// The line about what macOS blocks is awaited as well: until something says that there is none.
@MainActor @Test func theLineOnTopIsAwaitedToo() {
    let name = "refused-\(UUID())", defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    func next() -> FilesModel { FilesModel(home: home, defaults: defaults) }
    #expect(next().mayBeRefused, "nothing was ever read")
    next().scan = HomeScan()
    #expect(!next().mayBeRefused)
    var scan = HomeScan(); scan.refused = [.init(path: "/home/Pictures/Photos Library.photoslibrary", isProtected: true)]
    next().scan = scan
    #expect(next().mayBeRefused)
}

@Test func sizesAreShortOnBlocks() {
    let sizes = [118_400_000_000, 34_240_000_000, 2_000_000_000, 100_400_000, 999_700_000, 1_260_000_000_000, 99_960_000_000]
    #expect(sizes.map { brief($0).replacing("\u{00A0}", with: " ") } == ["118 GB", "34.2 GB", "2 GB", "100 MB", "1 GB", "1.3 TB", "100 GB"])
}

@Test func halfAYearIsOld() {
    let day = 86400.0
    func unused(_ days: Double) -> Bool { FileBlocks.tree([file("a.mov", used: .now - days * day)], apps: [], home: home).sizes[.unused] != nil }
    #expect(!unused(178) && unused(186))
}

@Test func aReadingSaysHowOldItIs() {
    let now = Date.now
    #expect([10, 60, 3000, 7300, 200_000].map { ago(now - $0, now: now) } == ["Read just now", "Read 1 minute ago", "Read 50 minutes ago", "Read 2 hours ago", "Read 2 days ago"])
}

@MainActor @Test func thePageOpensAndComesBack() throws {
    let model = Model(file: FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), mole: nil)
    model.go(.files); model.open(["Videos", "folder Movies"], state: .unused)
    #expect(model.trail.count == 2 && model.state == .unused && model.page.hasBlocks && !model.page.isList)
    model.open(["Applications", "Apps"], onlyUpdates: true); let first = model.updatesAsked
    model.open(model.trail, onlyUpdates: true); #expect(first > 0 && model.updatesAsked > first, "asked again on the same list, it turns to them again")
    model.go(.files); #expect(model.trail.isEmpty && model.state == nil && model.updatesAsked == 0, "a click in the menu goes back to the top")
    model.open(["Videos"]); model.go(.clean); model.go(.files); #expect(model.trail.isEmpty)
}

@MainActor @Test func theWayBackGoesOutByTheDoor() {
    let model = Model(file: FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), mole: nil)
    func page(_ ids: String...) -> Block { Block(id: "root", name: "root", parts: ids.map { Block(id: $0, name: $0, parts: [leaf("a", 1), leaf("b", 1)]) }) }
    let files = page("Movies", "Music"), dev = page("Projects", "Command line")
    model.go(.files); #expect(model.behind(files) == nil, "nowhere to go from the top")
    model.open(["Movies"]); model.open(["Movies", "a"])
    model.goBack(files); #expect(model.trail == ["Movies"], "one step at a time")
    // From a place to another page, and further.
    model.visit(.dev, ["Projects"], sought: "shop"); #expect(model.page == .dev && model.trail == ["Projects"] && model.sought == "shop")
    model.open(["Projects", "a"]); model.goBack(dev); #expect(model.page == .dev && model.trail == ["Projects"])
    model.goBack(dev); #expect(model.page == .files && model.trail == ["Movies"] && model.sought == nil, "where it came from")
    model.goBack(files); #expect(model.trail.isEmpty && model.behind(files) == nil)
    // To a page without blocks.
    model.visit(.clean); model.goBack(nil); #expect(model.page == .files)
    // The menu forgets the door.
    model.visit(.dev); model.go(.dev); #expect(model.behind(dev) == nil)
}

/// Every hour, the files are read again while the page is open.
@MainActor @Test func theSameFilesDrawNothingAgain() async throws {
    let place = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())")
    try FileManager.default.createDirectory(at: place.appending(path: "Movies"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: place) }
    try Data(repeating: 1, count: 1_100_000).write(to: place.appending(path: "Movies/a.mov"))
    let files = FilesModel(home: place), rooms = MapModel(), ai = AIModel(home: place)
    files.open()
    func wait(_ until: () -> Bool) async throws { for _ in 0..<500 where !until() { try await Task.sleep(for: .milliseconds(10)) } }
    try await wait { files.scan != nil }
    rooms.draw(files, ai); try await wait { rooms.map?.root.count == 1 }
    let date = files.scan!.date, changes = files.changes
    nonisolated(unsafe) var isDrawnAgain = false
    withObservationTracking { _ = rooms.map } onChange: { isDrawnAgain = true }
    files.readAgain()
    try await wait { files.scan!.date != date }; rooms.draw(files, ai); try await Task.sleep(for: .milliseconds(100))
    #expect(files.scan!.date != date && files.changes > changes && !isDrawnAgain)
    try Data(repeating: 2, count: 1_100_000).write(to: place.appending(path: "Movies/b.mov"))
    files.readAgain(); try await wait { files.scan!.items.count == 2 }
    rooms.draw(files, ai); try await wait { rooms.map?.root.count == 2 }
    #expect(isDrawnAgain && rooms.map?.root.count == 2)
}

/// The numbers a zoom moves are drawn, not worked out: the page under it is not built again.
@MainActor @Test func aPageOfBlocksIsQuickToBuild() throws {
    let root = Block(id: "", name: "", parts: (0..<30).map { n in Block(id: "b\(n)", name: "b\(n)", parts: (0..<200).map { leaf("p\($0)", 100 + n, 50) }) })
    let model = Model(file: FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), mole: nil)
    let host = NSHostingView(rootView: BlocksView(root: root, words: { _ in FileBlocks.words }) { _, _ in EmptyView() }.environment(model).environment(AIModel(home: home, root: home)).frame(width: 1400, height: 600))
    host.setFrameSize(CGSize(width: 1400, height: 600)); host.layoutSubtreeIfNeeded()
    // A slow machine must not fail it: what counts is that 8 times more things take about 8 times longer, not 64. Only its own work is timed, not its wait for the processor.
    func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }
    func best(_ size: Int) -> UInt64 {
        let blocks = (0..<12).map { n in Block(id: "b\(n)", name: "b\(n)", parts: (0..<size).map { leaf("p\($0)", 100 + n, 50) }) }
        return (0..<10).map { _ in let start = now(); _ = Shelf(blocks, in: CGSize(width: 1350, height: 580)); return now() - start }.min()!
    }
    let (few, many) = (best(100), best(800))
    #expect(many < few * 24, "\(few / 1000) µs for 1,200 things, \(many / 1000) µs for 9,600")
}

@Test func twoFingersToTheRightGoBackAndAScrollStaysAScroll() {
    func take(_ moves: (NSEvent.Phase, Double, Double)...) -> [Swipe.Step?] { var swipe = Swipe(); return moves.map { swipe.take($0.0, x: $0.1, y: $0.2) } }
    let far: [Swipe.Step?] = [.start, .move(0.5), .move(152.0 / 300.0), .end(isBack: true)]
    #expect(take((.began, 30, 1), (.changed, 120, 0), (.changed, 2, 0), (.ended, 0, 0)) == far)
    #expect(take((.began, 30, 0), (.changed, 3, 0), (.ended, 0, 0)).last == .end(isBack: false), "not far enough: the page stays")
    #expect(take((.began, 10, 0), (.changed, 20, 0), (.ended, 0, 0)).last == .end(isBack: true), "short, but fast")
    #expect(take((.began, 30, 0), (.changed, 200, 0), (.cancelled, 0, 0)).last == .end(isBack: false))
    #expect(take((.began, 0, 0), (.changed, 4, -1)) == [nil, .start], "the first event may not have moved yet")
    #expect(take((.began, 1, 5), (.changed, 90, 0), (.ended, 0, 0)) == [nil, nil, nil], "it started as a scroll")
    #expect(take((.began, -4, 0), (.changed, 90, 0)) == [nil, nil], "there is no way forward")
    #expect(take(([], 90, 0)) == [nil], "a mouse wheel has no fingers")

    var swipe = Swipe()
    _ = swipe.take(.began, x: 30, y: 0); _ = swipe.take(.ended, x: 0, y: 0)
    #expect(swipe.take([], x: 9, y: 9, isMomentum: true) == .rest, "the list under it does not move on its own")
    _ = swipe.take(.began, x: 0, y: 5)
    #expect(swipe.take([], x: 0, y: 9, isMomentum: true) == nil)
}
