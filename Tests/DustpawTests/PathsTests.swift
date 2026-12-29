import AppKit
import SwiftUI
import Testing
@testable import Dustpaw

/// The same day on every run: the Calendar would not look the same in January.
private let home = URL(fileURLWithPath: "/Users/ada"), size = CGSize(width: 860, height: 520), now = Date(timeIntervalSince1970: 1_798_000_000)
private func file(_ path: String, _ mb: Int = 200, _ kind: FileKind = .documents, from site: String? = nil) -> FileItem {
    FileItem(path: "/Users/ada/" + path, size: mb * 1_000_000, length: mb * 1_000_000, changed: now, used: now, origin: site.map { .site($0) }, kind: kind, inode: 1, isPackage: false, isHidden: path.hasPrefix("."))
}

/// The window without its cat: the models, and what watches over the path.
@MainActor private final class Desk {
    let model = Model(file: FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), mole: nil)
    let files = FilesModel(home: home, defaults: UserDefaults(suiteName: "paths-\(UUID())")!), ai = AIModel(home: home, root: home), rooms = MapModel(), days = DaysModel()
    private(set) var host: NSView?

    func read(_ items: [FileItem]) { var scan = HomeScan(); scan.items = items; files.scan = scan }
    func show(_ page: some View = EmptyView()) {
        host = NSHostingView(rootView: ZStack { page; BackKey() }.environment(model).environment(files).environment(ai).environment(rooms).environment(days))
        host?.layoutSubtreeIfNeeded()
    }
    /// SwiftUI tells what changed at its next turn.
    func wait(_ isDone: () -> Bool) async throws { for _ in 0..<500 { if isDone() { return }; host?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(10)) } }
}

/// A. Awaited, then empty: it keeps its place, and nobody can aim at it.
@MainActor @Test func anEmptyColumnDoesNotOpen() throws {
    let desk = Desk(), coming = desk.files.coming(.large)
    desk.read([file("Movies/a.mov", 300, .videos), file("Documents/b.pdf")])
    let page = try #require(desk.files.large).placed(like: coming), shelf = Shelf(of: page, in: size)
    let empty = try #require(shelf.columns.first { $0.id == "Photos" })
    #expect(shelf.aim(at: CGPoint(x: empty.frame.midX, y: 40)) == nil && page.way(["Photos"]).count == 1)
    var aim: Aim?, seen: Set<String> = []
    for _ in 0..<9 { aim = shelf.next(from: aim, .right); if let aim { seen.insert(aim.block) } }
    #expect(seen == ["Videos", "Documents"], "the arrows pass over it")
}

/// B. The open folder is gone: the path stops at the page above, and the next click opens something.
@MainActor @Test func aLostFolderLeavesThePath() async throws {
    let desk = Desk(), photos = (0..<3).map { file("Pictures/\($0).jpg", 200, .photos, from: "site\($0).com") }
    desk.read(photos); desk.model.go(.files); desk.files.cut = .large
    desk.model.open(["Photos", "site site1.com"]); desk.show()
    desk.files.forget([photos[1].path])
    try await desk.wait { desk.model.trail == ["Photos"] }
    #expect(desk.model.trail == ["Photos"] && desk.model.behind(desk.files.large) == .init(page: .files, trail: []))
}

/// C. The whole type is gone: back at the top, where the menu of the page is.
@MainActor @Test func aLostTypeLeadsToTheTop() async throws {
    let desk = Desk(), photo = file("Pictures/0.jpg", 200, .photos)
    desk.read([photo, file("Movies/a.mov", 300, .videos)]); desk.model.go(.files); desk.files.cut = .large
    desk.model.open(["Photos"]); desk.show()
    desk.files.forget([photo.path])
    try await desk.wait { desk.model.trail.isEmpty }
    #expect(desk.model.trail.isEmpty)
    // The last file of all: the page says so, and the three views stay within reach.
    desk.model.open(["Videos"]); desk.show(); desk.read([])
    try await desk.wait { desk.model.trail.isEmpty }
    #expect(desk.model.trail.isEmpty && desk.files.large?.parts.isEmpty == true)
}

// MARK: every path of every page

/// A little of everything, and more folders than fit on a page.
@MainActor private enum MadeUp {
    nonisolated static let day = now - 40 * 86400
    static let files: [FileItem] = {
        var all = (0..<40).map { file("Documents/d\($0).pdf", 900 - $0, .documents, from: "site\($0).com") }
        all += (0..<9).map { file("Folder \($0)/x.mov", 200 + $0, .videos) } + [file("Pictures/a.jpg", 150, .photos), file(".tool/disk.raw", 700), file("Music/a.mp3", 120, .music), file("Desktop/b.png", 130, .photos)]
        for index in all.indices { all[index].added = day - Double(index % 7) * 9 * 86400; if index % 3 == 0 { all[index].used = .distantPast } }
        return all
    }()
    static let apps = (0..<3).map { AppItem(path: "/Applications/App \($0).app", version: "1", size: 90_000_000 + $0, changed: day, opened: now, needsPassword: false) }
    static let leftovers: [Leftover] = {
        func one(_ kind: Leftover.Kind, _ path: String, _ name: String, _ state: Block.State, _ owner: Owner) -> Leftover { Leftover(kind: kind, path: path, name: name, root: path, owner: owner, bytes: 50_000_000, added: day, state: state) }
        let copies = (0..<6).map { one(.copy, "/Users/ada/copies/\($0)", "shop \($0 % 2)", .unused, .tool(.claude)) }, done = (0..<2).map { one(.project, "/Users/ada/done\($0)", "done\($0)", .unused, .you) }
        return copies + done + [one(.project, "/Users/ada/now", "now", .inUse, .you), one(.project, "/Users/ada/maybe", "maybe", .unknown, .unknown), one(.build, "/Users/ada/now/.build", "now", .unused, .you), one(.temporary, "/private/tmp/claude-501/1", "1", .unused, .tool(.claude)),
                                one(.copy, "/Users/ada/Library/Application Support/Agent/worktrees/a", "shop 0", .unused, .tool(.claude))]
    }()
    static let things: [DevBlocks.Thing] = DevBlocks.things(leftovers, [], [], [], sizes: [:], owners: [:]) + (0..<4).map { n in
        DevBlocks.Thing(id: "tool \(n)", bytes: 9_000_000, state: .inUse, owner: n < 2 ? .you : .unknown, family: n < 3 ? .tools : .languages, group: n < 3 ? .init(.tools, n < 2 ? "Homebrew" : "npm", n < 2 ? "Homebrew" : "npm", "tool", .terminalMenu, "") : .init(.languages, "Python", "Python", "version", .code, ""), added: day, name: "tool \(n)")
    }
    static let map = RoomMap(files, apps, things, [Piece(path: "/Users/ada/.models", kind: .tool, bytes: 80_000_000, changed: day), Piece(path: "/Users/ada/Library/Application Support/Notes", kind: .appData, bytes: 70_000_000, changed: day)], leftovers: leftovers, home: home, now: now)
    static let large = FileBlocks.tree(files, apps: [], home: home, now: now, name: "Large")
    /// The first blocks of each page.
    static let pages: [(name: String, page: Page, root: Block)] = {
        let twice = FileBlocks.twice([[files[0], files[1]], [files[41], files[42]], [files[50], files[51]]])
        let held = FileBlocks.tree(files.filter { $0.kind != .photos }, apps: [], home: home, now: now).placed(like: FileBlocks.coming())
        let years = Days.years(files, apps, things, isWhole: true, home: home, now: now).map { ("Calendar \($0.id)", Page.calendar, $0) }
        return [("Large", .files, large), ("Large, awaited", .files, held), ("Duplicates", .files, twice), ("All files", .files, map.inside),
                ("AI and dev", .dev, DevBlocks.tree(things, .family)), ("AI and dev by owner", .dev, DevBlocks.tree(things, .owner)), ("AI and dev, still read", .dev, DevBlocks.tree(things, .family, coming: [.talks, .gear]))] + years
    }()
}
/// The same tree without one of its blocks, wherever it is.
private func without(_ gone: ArraySlice<String>, in block: Block) -> Block {
    let id = gone.first!, rest = gone.dropFirst()
    var parts = block.parts
    if id.hasPrefix("others."), let kept = Int(id.dropFirst(7)) {
        let hidden = Block(id: id, name: id, parts: Array(parts.dropFirst(kept)))
        parts = Array(parts.prefix(kept)) + (rest.isEmpty ? [] : without(rest, in: hidden).parts)
    } else if let index = parts.firstIndex(where: { $0.id == id }) {
        if rest.isEmpty { parts.remove(at: index) } else { parts[index] = without(rest, in: parts[index]) }
    }
    var new = Block(id: block.id, name: block.name, noun: block.noun, parts: parts)
    (new.grid, new.lines, new.isPersonal, new.owner) = (block.grid, block.lines, block.isPersonal, block.owner)
    return new
}

/// Clicks on all there is, and says what went wrong.
@MainActor private struct Walk {
    let model = Model(file: FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), mole: nil), ai = AIModel(home: home, root: home)
    let page: Page, size: CGSize
    private(set) var clicks = 0, doors = 0, wrong: Set<String> = []
    init(_ page: Page, _ size: CGSize) { (self.page, self.size) = (page, size) }

    /// What can be clicked on the open page, as the pointer finds it.
    private mutating func clickable(_ root: Block) -> [() -> Void] {
        let model = model, ai = ai, block = root.way(model.trail).last!
        if block.isStory { return block.parts.flatMap { part -> [() -> Void] in part.lines.map { line in { model.open(line, of: part) } } + [{ model.open(nil, of: part) }] } }
        let shelf = Shelf(of: block, in: size)
        return shelf.columns.flatMap { column -> [() -> Void] in
            // Its head, then each of its bars.
            let heights: [CGFloat] = [4] + column.bars.map(\.frame.midY), points = heights.map { CGPoint(x: column.frame.midX, y: column.frame.minY + $0) }
            let aims = points.compactMap(shelf.aim)
            if aims.isEmpty == column.block.opens { wrong.insert("\(model.trail) \(column.id): it looks like what it is not") }
            return aims.map { aim in { model.open(column.block, aim.slice.map { column.bars[$0].slice }, in: root, ai) } }
        }
    }
    /// From the open page: it is there, it shows something, and the way back ends at the top.
    private mutating func check(_ root: Block, _ how: String) {
        let trail = model.trail, block = root.way(trail).last!
        if root.left(of: trail) != trail { wrong.insert("\(how): \(trail) is not there") }
        if !trail.isEmpty, block.parts.isEmpty, block.things.isEmpty { wrong.insert("\(how): \(trail) shows nothing") }
        while !model.trail.isEmpty {
            let before = model.trail
            model.goBack(root)
            guard model.trail.count < before.count else { wrong.insert("\(how): no way back from \(before)"); break }
        }
        if model.behind(root) != nil { wrong.insert("\(how): something is above the top") }
        model.open(trail)
    }
    /// One click on each thing of the open page. Returns where they led.
    private mutating func click(_ root: Block, _ how: String) -> [[String]] {
        let start = model.trail
        return clickable(root).compactMap { click in
            click(); clicks += 1
            defer { if model.page != page { model.go(page) }; model.open(start) }
            guard model.page == page else {
                // Out by a door, and back to the very page.
                doors += 1; model.goBack(nil)
                if model.page != page || model.trail != start { wrong.insert("\(how): the door of \(start) does not lead back") }
                return nil
            }
            guard model.trail != start else { wrong.insert("\(how): a click on \(start) opens nothing"); return nil }
            check(root, how)
            return model.trail
        }
    }

    mutating func everywhere(_ root: Block, most: Int) {
        var waiting: [[String]] = [[]], seen: Set<[String]> = [[]], isDeep = false
        model.go(page)
        // Near and deep pages in turn: the end may not be reached.
        while !waiting.isEmpty, clicks < most {
            let trail = isDeep ? waiting.removeLast() : waiting.removeFirst()
            isDeep.toggle()
            model.open(trail)
            if !root.way(trail).last!.parts.isEmpty { for next in click(root, "click") where seen.insert(next).inserted { waiting.append(next) } }
            // Each block on the way disappears in its turn, while the page is open.
            for place in trail.indices {
                model.open(trail)
                let left = without(trail[...place], in: root)
                model.cut(to: left)
                if !model.trail.elementsEqual(trail.prefix(model.trail.count)) || model.trail.count > place { wrong.insert("lost: \(trail) without \(trail[place]) leads to \(model.trail)") }
                check(left, "lost")
                if left.way(model.trail).last!.parts.count > 0 { _ = click(left, "lost") }
            }
        }
    }
}

/// No click leads nowhere, no page is without a way back, and going back always ends at the top. Also when what is open disappears.
@MainActor @Test func everyPathLeadsSomewhereAndBack() async {
    for one in MadeUp.pages {
        for size in [CGSize(width: 676, height: 500), CGSize(width: 1400, height: 700)] {
            var walk = Walk(one.page, size)
            // The blocks of what does not fit nest: without an end, it would go on for hours.
            walk.everywhere(one.root, most: 400)
            #expect(walk.wrong.isEmpty, "\(one.name): \(walk.wrong.sorted().prefix(5))")
            #expect(walk.clicks > 4 && (walk.doors > 0) == (one.name == "All files"), "\(one.name): \(walk.clicks) clicks, \(walk.doors) doors")
            // The other tests wait for the main thread too.
            await Task.yield()
        }
    }
}

// MARK: out by a door

/// A door changes the view it leads to: the way back puts it as it was. Two doors in a row lead back twice.
@MainActor @Test func theWayBackPutsTheViewBack() {
    let desk = Desk(), model = desk.model, files = desk.files, ai = desk.ai
    ai.lens = .owner; model.go(.files)
    model.visit(.init(page: .dev, trail: []), ai); #expect(model.page == .dev && ai.lens == .family)
    model.goBack(ai.blocks); #expect(model.page == .files && ai.lens == .owner)
    // Files, its caches in Clean, then the large files.
    model.visit(.init(page: .clean, trail: []), ai)
    files.cut = .large; model.visit(.files) { files.cut = .all }
    model.goBack(files.large); #expect(model.page == .clean && files.cut == .all && model.behind(nil)?.page == .files)
    model.goBack(nil); #expect(model.page == .files && model.behind(nil) == nil, "it ends")
    // From one view of Files to another.
    files.cut = .all; model.visit(.files, ["Applications", "Apps"], onlyUpdates: true) { files.cut = .large }
    #expect(model.updatesAsked == 1 && model.behind(MadeUp.map.inside) == .init(page: .files, trail: []))
    model.goBack(MadeUp.map.inside); #expect(files.cut == .large && model.trail.isEmpty && model.behind(files.large) == nil)
    // Two quick clicks on a door of Clean are one.
    var hidden: [() -> Void] = []
    model.go(.clean); model.turn = { hidden.append($0) }; files.cut = .all
    for _ in 0..<2 { let cut = files.cut; files.cut = .large; model.visit(.files) { files.cut = cut } }
    model.turn = { $0() }; hidden.forEach { $0() }
    model.goBack(files.large); #expect(model.page == .clean && files.cut == .all)
}

/// A scan started on a page that a door led to: the way back is still there.
@MainActor @Test func aScanKeepsTheWayBack() {
    let model = Desk().model
    model.go(.files); model.visit(.clean); model.preview(.clean); defer { model.cancel() }
    #expect(model.isRunning && model.behind(nil)?.page == .files)
    model.cancel(); model.go(.clean); #expect(model.behind(nil) == nil, "the menu forgets it")
}

/// Two fingers on the trackpad.
private final class Fingers: NSEvent {
    private var step = NSEvent.Phase.began, far: CGFloat = 0
    private weak var place: NSWindow?
    override var type: NSEvent.EventType { .scrollWheel }
    override var window: NSWindow? { place }
    override var phase: NSEvent.Phase { step }
    override var momentumPhase: NSEvent.Phase { [] }
    override var scrollingDeltaX: CGFloat { far }
    override var scrollingDeltaY: CGFloat { 0 }
    @MainActor static func goBack(in window: NSWindow) {
        for (step, far) in [(NSEvent.Phase.began, CGFloat(30)), (.changed, 200), (.ended, 0)] {
            let event = Fingers()
            (event.step, event.far, event.place) = (step, far, window)
            NSApplication.shared.sendEvent(event)
        }
    }
}
private struct LargePage: View {
    @Environment(FilesModel.self) private var files
    var body: some View { BlocksView(root: files.large ?? files.coming(.large), words: { _ in FileBlocks.words }) { _, _ in EmptyView() }.frame(width: 860, height: 520) }
}

/// The page was open before its files were read: two fingers go by what is there now. One step up, or out by the door.
@MainActor @Test(.enabled(if: NSEvent.isSwipeTrackingFromScrollEventsEnabled)) func twoFingersKnowWhatIsOnThePage() async throws {
    // In turn, not side by side: every page of the process hears the fingers.
    for trail in [["Photos", "site site1.com"], []] {
        let desk = Desk(), model = desk.model
        model.go(.clean); desk.files.cut = .large; model.visit(.files); model.open(trail); desk.show(LargePage())
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false; window.contentView = desk.host; defer { window.contentView = nil }
        desk.read((0..<3).map { file("Pictures/\($0).jpg", 200, .photos, from: "site\($0).com") } + [file("Movies/a.mov", 300, .videos)])
        try await desk.wait { Fingers.goBack(in: window); return model.page != .files || model.trail != trail }
        #expect(model.page == (trail.isEmpty ? .clean : .files))
        #expect(model.trail == Array(trail.prefix(1)))
    }
}
