import SwiftUI

/// Where things are, worked out from what the other pages read. No reading of its own.
@MainActor @Observable
final class MapModel {
    /// Nil until the home folder has been read once.
    private(set) var map: RoomMap?
    private(set) var days = MapDays()
    /// The room in the panel.
    var chosen: Room?
    var search = "" { didSet { if search != oldValue { look() } } }
    /// Nil without a search.
    private(set) var found: [RoomMap.Name]?
    /// The one to start with has the most to give back. It stays: the panel never changes on its own.
    private(set) var first: Room?
    /// What keeps its place while it is read: the rooms of the last time, or any that may come.
    private var awaited: Set<Room>
    /// The rooms on the page.
    var places: Set<Room> { awaited.union(map?.root.parts.compactMap { Room(rawValue: $0.id) } ?? []) }
    /// From then on, a room without anything is an empty one.
    private(set) var isRead = false

    private let file: URL?
    @ObservationIgnored private var drawing: Task<Void, Never>?
    @ObservationIgnored private var looking: Task<Void, Never>?

    /// `file` keeps what each room weighed. Without one, nothing is kept.
    init(file: URL? = nil) {
        self.file = file
        let last = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(MapDays.self, from: $0) } ?? MapDays()
        days = last
        awaited = last.rooms ?? Set(Room.allCases.filter { $0 != .homebrew || $0.folder(.homeDirectory) != nil })
    }

    /// Empty rooms leave between two visits, never under the eyes.
    func tidy() { if isRead { awaited = [] } }

    /// Away from the main thread. A page that would look the same is left alone.
    func draw(_ files: FilesModel, _ ai: AIModel) {
        drawing?.cancel()
        drawing = Task {
            let scan = files.scan, items = files.items
            guard !Task.isCancelled, scan != nil || !items.isEmpty else { return }
            let home = files.home, apps = files.apps ?? [], pieces = (scan?.pieces ?? []) + (files.hidden?.pieces ?? []), own = ai.onMap
            // Until all is read, a room weighs less than it does, and nothing is said to be old.
            let isRead = scan != nil && files.hidden != nil && files.apps != nil && ai.date != nil && !files.isReading
            let isWhole = isRead && !ai.isReading && !(scan?.refused ?? []).contains { FilesModel.asked(in: home).contains($0.path) }
            let (new, isNew) = await Task.detached(priority: .userInitiated) { [map] in
                let bundles = Dictionary(apps.compactMap { app in Bundle(path: app.path)?.bundleIdentifier.map { ($0, app.path) } }) { first, _ in first }
                let new = RoomMap(items, apps, own.things, pieces, leftovers: own.leftovers, names: own.names, held: own.held, bundles: bundles, home: home, now: scan == nil ? .distantPast : .now)
                return (new, new != map)
            }.value
            guard !Task.isCancelled else { return }
            if isNew { map = new; look() }
            if isRead { self.isRead = true }
            if scan != nil, first.map({ new.block($0) == nil }) ?? true { first = new.root.parts.max { ($0.sizes[.unused] ?? 0, $1.name) < ($1.sizes[.unused] ?? 0, $0.name) }.flatMap { Room(rawValue: $0.id) } }
            guard isWhole else { return }
            days.keep(new, on: .now)
            guard let file else { return }
            await Task.detached(priority: .utility) { [days] in
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(days).write(to: file, options: .atomic)
            }.value
        }
    }

    /// Among the names that are already here: nothing is read.
    private func look() {
        looking?.cancel()
        guard !search.trimmingCharacters(in: .whitespaces).isEmpty, let map else { found = nil; return }
        looking = Task { [search] in
            let names = await Task.detached(priority: .userInitiated) { map.find(search) }.value
            if !Task.isCancelled { found = names }
        }
    }
}

extension AIModel {
    /// What the places take from here. What belongs to a project is weighed with it.
    var onMap: (things: [DevBlocks.Thing], leftovers: [Leftover], names: [String: String], held: [String: Int]) {
        let gear = (gear ?? []).filter { $0.project == nil }, talks = conversations ?? [], tools = programs ?? [], leftovers = leftovers ?? [], ids = Set(gear.map(\.id))
        let names = leftovers.map { ($0.id, $0.name) } + tools.map { ($0.id, $0.title) } + talks.map { ($0.id, $0.title) } + gear.map { ($0.id, $0.name) }
        let held = talks.map { ($0.file.path, $0.bytes) } + gear.map { ($0.file.path, $0.bytes ?? 0) } + tools.compactMap { one in one.weighed.first.map { ($0.path, sizes[one.id] ?? 0) } }
        return (things.filter { $0.family != .gear || ids.contains($0.id) }, leftovers, Dictionary(names) { first, _ in first }, Dictionary(held, uniquingKeysWith: +))
    }
}

extension Model {
    /// A door leads to a kind of thing, whoever put it there.
    func visit(_ door: Place, _ ai: AIModel) {
        guard door.page == .dev else { return visit(door.page) }
        let lens = ai.lens
        ai.lens = .family
        visit(.dev, ai.blocks?.reached(door.trail) ?? []) { ai.lens = lens }
    }
    /// A click on a block, or on one of its slices: out by its door, or further in.
    func open(_ block: Block, _ slice: Block.Slice? = nil, in root: Block, _ ai: AIModel) {
        guard block.opens else { return }
        if let door = block.door { return visit(.init(page: door.page, trail: door.trail + [slice?.part].compactMap { $0 }), ai) }
        open(root.opened(trail + [block.id, slice?.part].compactMap { $0 }), state: slice?.state)
    }
    /// From a day: one thing in its list, or all of them.
    func open(_ line: Block.Line?, of part: Block) {
        open(trail + [part.id] + (line.flatMap { part.trail(to: $0.id) } ?? part.opened([])), sought: line?.id)
    }
}

/// The Mac seen from above: what the Finder shows, what it hides, and doors to the other pages.
struct PlacesView: View {
    @Environment(MapModel.self) private var rooms
    @Environment(FilesModel.self) private var files
    @Environment(AIModel.self) private var ai
    @Environment(Model.self) private var model

    var body: some View {
        ZStack {
            if let map = rooms.map, map.root.parts.isEmpty, rooms.isRead { Message(title: "Nothing to show", text: "Files under 1 MB are not listed.") { IconView(.map) } }
            else if let map = rooms.map, !model.trail.isEmpty {
                BlocksView(root: map.inside, words: Days.words, hasTop: false) { block, state in
                    if block.id == RoomMap.folders { KeptList(block: block, map: map) } else { FilesList(block: block, state: state) }
                }
                .transition(.opacity)
            } else { Plan(map: rooms.map ?? .unread).transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.2), value: model.trail.isEmpty)
        .onAppear { if files.storage == nil { Task { await files.weigh(isWhole: false) } } }
        .onDisappear { rooms.search = "" }
        .onChange(of: [files.changes, files.early.count], initial: true) { rooms.draw(files, ai) }
        .onChange(of: ai.blocks) { rooms.draw(files, ai) }
        .onChange(of: [files.hidden?.date, ai.date]) { rooms.draw(files, ai) }
    }
}

// MARK: the places

private struct Plan: View {
    let map: RoomMap
    @Environment(MapModel.self) private var rooms
    @Environment(FilesModel.self) private var files
    @Environment(AIModel.self) private var ai
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wait: Task<Void, Never>?
    @State private var dash = Dash()
    @FocusState private var isFocused: Bool
    /// Not a Double: next to the sizes of a page, Swift 6.0 no longer knows which + to take.
    private static let margin: CGFloat = 24

    var body: some View {
        GeometryReader { geo in page(geo) }
            .onAppear { isFocused = true; rooms.tidy() }
            .onDisappear { wait?.cancel() }
    }

    /// Nil while it is being read.
    private func bytes(_ room: Room) -> Int? {
        if room == .macOS { return files.storage?.shares[room.rawValue] }
        if let block = map.block(room) { return block.bytes }
        return rooms.isRead ? 0 : nil
    }

    // In small parts: Swift 6.0 gives up on a long one.
    private func page(_ geo: GeometryProxy) -> some View {
        var all: Set<Room> = rooms.places
        if bytes(.macOS) != 0 { all.insert(.macOS) }
        let isSmall = geo.size.width < 860, side: CGFloat = isSmall ? 204 : 232
        let width: CGFloat = geo.size.width - 2 * Self.margin - side - 16, height: CGFloat = geo.size.height - 18
        let floor = Floor(all, in: CGSize(width: width, height: height)), chosen = self.chosen(all)
        return HStack(alignment: .top, spacing: 16) {
            plan(floor, chosen, isSmall: isSmall)
            VStack(spacing: 0) { search; panel(chosen).frame(maxHeight: .infinity) }.frame(width: side).background(Theme.backdrop, in: .rect(cornerRadius: 13))
        }
        .padding(.horizontal, Self.margin).padding(.bottom, 18)
    }
    private func chosen(_ all: Set<Room>) -> Room? {
        if let found = rooms.found?.first { return found.room }
        if let chosen = rooms.chosen, all.contains(chosen) { return chosen }
        return rooms.first
    }

    private func plan(_ floor: Floor, _ chosen: Room?, isSmall: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            block(floor.blocks[0], isSmall ? "In the Finder" : "What the Finder shows", isDark: false)
            block(floor.blocks[1], "What stays hidden", isDark: true)
            ForEach(Room.allCases.filter { floor.rooms[$0] != nil }, id: \.self) { room in button(room, floor.rooms[room]!, chosen) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onContinuousHover { point($0, floor) }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: rooms.found)
        .focusable().focused($isFocused).focusEffectDisabled()
        .onMoveCommand { move($0, floor, chosen) }
        .onKeyPress(.return) { chosen.map(go); return .handled }
    }
    private func button(_ room: Room, _ frame: CGRect, _ chosen: Room?) -> some View {
        let block = map.block(room), bytes = bytes(room), isFound: Bool = rooms.found.map { $0.contains { $0.room == room } } ?? true
        let label: String = room.door.map { "\(room.rawValue), \(weight(bytes)), opens \($0.page.rawValue)" } ?? block.map { spoken($0, Days.words($0)) } ?? "\(room.rawValue), \(weight(bytes))\(room == .macOS ? ", locked" : "")"
        return Button { go(room) } label: { RoomCard(room: room, block: block, bytes: bytes, faces: map.faces[room] ?? [], size: frame.size).equatable() }
            .buttonStyle(.plain)
            .overlay { if room == chosen { RoundedRectangle(cornerRadius: 12).strokeBorder(room.isHidden ? .white : Theme.accent, lineWidth: 2.5).padding(-3.5) } }
            .opacity(isFound ? 1 : 0.35)
            .accessibilityLabel(label)
            .accessibilityAddTraits(room == chosen ? .isSelected : [])
            .frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
    }
    private func move(_ direction: MoveCommandDirection, _ floor: Floor, _ chosen: Room?) {
        let arrow: Shelf.Arrow
        switch direction { case .left: arrow = .left; case .right: arrow = .right; case .up: arrow = .up; case .down: arrow = .down; @unknown default: return }
        if let next = floor.next(from: chosen, arrow) { rooms.chosen = next }
    }

    /// At once. Only the way to the buttons of the panel, that goes over other rooms, changes nothing.
    private func point(_ phase: HoverPhase, _ floor: Floor) {
        wait?.cancel()
        guard case .active(let point) = phase else { return dash = Dash() }
        let isOnItsWay = dash.move(to: point, at: ProcessInfo.processInfo.systemUptime)
        guard let room = floor.rooms.first(where: { $0.value.contains(point) })?.key, room != rooms.chosen else { return }
        guard isOnItsWay else { return rooms.chosen = room }
        // It stopped here after all.
        wait = Task { try? await Task.sleep(for: .seconds(0.1)); if !Task.isCancelled { rooms.chosen = room } }
    }
    private func go(_ room: Room) {
        rooms.chosen = room
        if let door = room.door { model.visit(door, ai) } else if map.block(room) != nil { model.open(map.inside.opened([room.rawValue])) }
    }

    private func block(_ frame: CGRect, _ title: String, isDark: Bool) -> some View {
        RoundedRectangle(cornerRadius: 14).fill(isDark ? Theme.hidden : Theme.shown)
            .overlay(alignment: .topLeading) { Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(isDark ? .white : Theme.text).padding(.leading, 14).padding(.top, 8).accessibilityAddTraits(.isHeader) }
            .frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
    }

    // MARK: the panel

    private var search: some View {
        @Bindable var rooms = rooms
        return HStack(spacing: 6) {
            IconView(.search).foregroundStyle(Theme.secondary)
            TextField("Find anything", text: $rooms.search).textFieldStyle(.plain).font(Theme.body).onKeyPress(.escape) { rooms.search = ""; return .handled }
        }
        .padding(.horizontal, 10).frame(height: 34).background(Theme.raised, in: .rect(cornerRadius: 8)).padding([.horizontal, .top], 8)
    }

    @ViewBuilder private func panel(_ chosen: Room?) -> some View {
        if let found = rooms.found {
            if found.isEmpty { Message(title: "Nothing matches “\(rooms.search)”", text: "Files under 1 MB are not listed.") { IconView(.search) } } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) { ForEach(found) { name in FoundRow(name: name) { open(name) } } }.padding(8)
                }
            }
        } else if let chosen {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView { RoomFacts(room: chosen, block: map.block(chosen), bytes: bytes(chosen), grown: rooms.days.grown(chosen, map)).frame(maxWidth: .infinity, alignment: .leading) }.scrollBounceBehavior(.basedOnSize)
                VStack(spacing: 8) {
                    if let door = chosen.door {
                        Button("Open \(door.page.rawValue)") { go(chosen) }.buttonStyle(ActionButtonStyle(kind: .primary))
                        // No other page lists these.
                        if let folders = map.inside.way([chosen.rawValue, RoomMap.folders]).last, folders.id == RoomMap.folders {
                            Button("\(folders.name), \(brief(folders.bytes))") { model.open([chosen.rawValue, RoomMap.folders]) }.buttonStyle(ActionButtonStyle())
                        }
                    } else if map.block(chosen) != nil { Button("Go in") { go(chosen) }.buttonStyle(ActionButtonStyle(kind: .primary)) }
                    if let folder = chosen.folder(files.home) { Button("Show in the Finder") { NSWorkspace.shared.open(folder) }.buttonStyle(ActionButtonStyle()) }
                }
            }
            .padding(16)
        } else {
            VStack(alignment: .leading, spacing: 20) {
                Coming(width: 110, height: 16)
                ForEach(0..<3, id: \.self) { _ in VStack(alignment: .leading, spacing: 8) { Coming(width: 80, height: 9, radius: 4); Coming(height: 12, radius: 4) } }
                Spacer(minLength: 0)
                // The two buttons.
                VStack(spacing: 8) { Coming(height: 34, radius: 8); Coming(height: 34, radius: 8) }
            }
            .padding(16)
        }
    }
    private func open(_ name: RoomMap.Name) {
        rooms.chosen = name.room
        rooms.search = ""
        guard name.id != name.room.rawValue else { return }
        if let trail = map.inside.trail(to: name.id) { model.open(trail, sought: name.id) }
        else if let trail = ai.blocks?.trail(to: name.id) { model.visit(.dev, trail, sought: name.id) }
    }
}

private struct FoundRow: View {
    let name: RoomMap.Name
    let open: () -> Void
    @State private var isHovered = false
    var body: some View {
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name.name).font(Theme.label).lineLimit(1).truncationMode(.middle)
                    Text(name.id == name.room.rawValue ? "A place" : [name.room.rawValue, name.part].compactMap { $0 }.joined(separator: " › ")).font(Theme.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(brief(name.bytes)).font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit().fixedSize()
            }
            .padding(.horizontal, 8).padding(.vertical, 6).background(isHovered ? Theme.chosen : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }
    }
}

/// Nil while it is being read. Smaller things are not listed: nothing says that it is empty.
private func weight(_ bytes: Int?) -> String { bytes.map { $0 == 0 ? "under 1 MB" : brief($0) } ?? "being read" }
/// In words, or where they will be.
private struct Weight: View {
    let bytes: Int?
    var more = "", isDark = false
    var body: some View { if let bytes { Text((bytes == 0 ? "Under 1 MB" : brief(bytes)) + more) } else { Coming(width: 44, height: 9, radius: 4).opacity(isDark ? 0.35 : 1).padding(.vertical, 3) } }
}

/// Its name, its weight, and how much of it is in blue.
private struct RoomCard: View, Equatable {
    let room: Room
    let block: Block?
    let bytes: Int?
    let faces: [String]
    let size: CGSize

    var body: some View {
        if let door = room.door, size.height >= 40 { behind(door.page) } else { open }
    }

    /// Another page lists what is in it: no blue here, it is counted there.
    private func behind(_ page: Page) -> some View {
        let isDark = room.isHidden, shape = RoundedRectangle(cornerRadius: 9)
        return VStack(alignment: .leading, spacing: 1) {
            Text(room.rawValue).font(.system(size: 13, weight: .semibold)).foregroundStyle(isDark ? .white : Theme.text)
            Weight(bytes: bytes, isDark: isDark).font(.system(size: 12)).foregroundStyle(isDark ? Color(hex: 0xB9C2CD) : Theme.secondary).monospacedDigit()
            Spacer(minLength: 0)
            // A name cut short leads nowhere.
            ViewThatFits(in: .horizontal) { Text("\(page.rawValue) →"); Text("Open →") }.font(.system(size: size.width < 90 ? 10.5 : 12, weight: .medium)).foregroundStyle(isDark ? Color(hex: 0x9CC7FF) : Theme.accent)
        }
        .lineLimit(1).minimumScaleFactor(0.75).padding(.leading, size.width < 90 ? 8 : 10).padding(.trailing, 4).padding(.top, 8).padding(.bottom, 10)
        .frame(width: size.width, height: size.height, alignment: .leading)
        .background(isDark ? .clear : Theme.raised.opacity(0.5), in: shape)
        .overlay { if isDark { DoorEdge(radius: 9, ink: Color(hex: 0x66717D)) } else { DoorEdge(radius: 9) } }
        .contentShape(shape)
    }

    private var open: some View {
        let isDark = room.isHidden, isStrip = size.height < 40, ink: Color = isDark ? .white : Theme.text, soft = isDark ? Color(hex: 0xB9C2CD) : Theme.secondary, isLarge = room == .movies && size.width > 170
        return ZStack(alignment: .topLeading) {
            (isDark ? Theme.hiddenCard : Theme.raised)
            if room == .macOS { Hatch().stroke(Color(light: 0x3B4653, dark: 0x303338), lineWidth: 5) }
            if isStrip {
                HStack(spacing: 8) {
                    if !isDark { FolderPicture(room: room).frame(width: 20, height: 20) }
                    Text(room.rawValue).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink)
                    Weight(bytes: bytes, more: room == .macOS ? ", locked" : "", isDark: isDark).font(.system(size: 12)).foregroundStyle(soft)
                    Spacer(minLength: 0)
                    if room == .macOS { IconView(.lockSolid).foregroundStyle(soft) } else if let unused { Text("\(brief(unused)) not opened").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent) }
                }
                .padding(.horizontal, 12).frame(maxHeight: .infinity)
            } else {
                // It rises under the name, never over it.
                let head = isLarge ? 62.0 : 48.0
                if let unused, let bytes, bytes > 0 {
                    Rectangle().fill(isDark ? Color(light: 0x1F6FEB, dark: 0x0C71EB) : Theme.solid).frame(height: max(5, (size.height - head) * Double(unused) / Double(bytes))).frame(maxHeight: .infinity, alignment: .bottom)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(room.rawValue).font(.system(size: isLarge ? 17 : 13, weight: .semibold)).foregroundStyle(ink)
                    Weight(bytes: bytes, isDark: isDark).font(.system(size: isLarge ? 14 : 12)).foregroundStyle(soft).monospacedDigit()
                }
                .lineLimit(1).minimumScaleFactor(0.75).padding(.leading, isLarge ? 14 : size.width < 90 ? 8 : 10).padding(.trailing, 4).padding(.top, isLarge ? 12 : 8)
                let left = size.height - head - 10, side = min(isLarge ? 84 : isDark ? 26 : 44, left, size.width - 20)
                if side >= 16 { Group { if isDark { logos(side) } else { FolderPicture(room: room).frame(width: side, height: side) } }.padding(.leading, isLarge ? 14 : 10).padding(.bottom, 10).frame(maxHeight: .infinity, alignment: .bottomLeading) }
            }
        }
        .frame(width: size.width, height: size.height).clipShape(.rect(cornerRadius: 9)).contentShape(.rect(cornerRadius: 9))
    }

    private var unused: Int? { block?.sizes[.unused].flatMap { $0 > 0 ? $0 : nil } }
    /// Who fills it: AI tools, or apps.
    private func logos(_ side: Double) -> some View {
        let most = max(1, Int((size.width - 16) / (side + 6)))
        let marks = Tool.allCases.map(Owner.tool).filter { block?.marks.contains($0) == true }.prefix(most)
        return HStack(spacing: 6) {
            ForEach(Array(marks), id: \.self) { OwnerMark(owner: $0, size: side) }
            ForEach(faces.prefix(max(0, most - marks.count)), id: \.self) { AppIcon(path: $0, size: side) }
        }
    }
}

/// The one macOS draws.
struct FolderPicture: View {
    let room: Room
    @MainActor private static var known: [Room: NSImage] = [:]
    var body: some View { Image(nsImage: picture).resizable().interpolation(.high).accessibilityHidden(true) }
    private var picture: NSImage {
        if let one = Self.known[room] { return one }
        let name = switch room { case .movies: "MovieFolderIcon"; case .applications: "ApplicationsFolderIcon"; case .documents: "DocumentsFolderIcon"; case .pictures: "PicturesFolderIcon"; case .downloads: "DownloadsFolder"; case .code: "DeveloperFolderIcon"; case .music: "MusicFolderIcon"; case .desktop: "DesktopFolderIcon"; default: "HomeFolderIcon" }
        let one = NSImage(contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/\(name).icns") ?? NSWorkspace.shared.icon(for: .folder)
        Self.known[room] = one
        return one
    }
}

/// Three questions: what is it, who puts things there, can I remove things?
private struct RoomFacts: View {
    let room: Room
    let block: Block?
    let bytes: Int?
    let grown: (bytes: Int, since: Date)?

    var body: some View {
        let words = room.words, unused = block?.sizes[.unused]
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) { Text(room.rawValue).font(.system(size: 18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader); Spacer(minLength: 6); Weight(bytes: bytes).font(.system(size: 15, weight: .semibold)).monospacedDigit().fixedSize() }
                if let place = words.place { Text(place).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.secondary).textSelection(.enabled) }
                if let grown { Text("\(brief(grown.bytes)) more than on \(grown.since.formatted(.dateTime.month(.wide).day().locale(english)))").font(Theme.caption).foregroundStyle(Theme.text).padding(.top, 3) }
                if room.door == nil, let unused, let block { HStack(spacing: 6) { Swatch(state: .unused); Text("\(brief(unused)) \(Days.words(block).label(.unused))").font(Theme.caption) }.padding(.top, 3) }
            }
            part("What is it") { text(words.what) }
            part("Who puts things there") {
                let marks = (Tool.allCases.map(Owner.tool) + [.you]).filter { block?.marks.contains($0) == true }
                if marks.isEmpty { text(words.who) } else { ForEach(marks.prefix(4), id: \.self) { mark in HStack(spacing: 7) { OwnerMark(owner: mark, size: 18); Text(mark.name).font(Theme.body) } } }
            }
            part("Can I remove things?") {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    IconView(words.level == .good ? .circleCheckSolid : words.level == .warning ? .warningSolid : .lockSolid).foregroundStyle(words.level == .busy ? Theme.secondary : words.level.fill).alignmentGuide(.firstTextBaseline) { $0.height - 3 }
                    text(words.can)
                }
            }
        }
    }
    private func part(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) { Text(title).font(Theme.caption).foregroundStyle(Theme.secondary).accessibilityAddTraits(.isHeader); content() }
    }
    private func text(_ words: String) -> some View { Text(words).font(Theme.body).fixedSize(horizontal: false, vertical: true) }
}

extension Room {
    /// `busy` stands for a lock: neither good nor bad.
    var words: (place: String?, what: String, who: String, level: Mood.Level, can: String) {
        switch self {
        case .movies: ("~/Movies", "Films and recordings.", "You, and your video apps.", .good, "Yes. All of it is yours to sort.")
        case .applications: ("/Applications", "Your apps.", "You, when you install one.", .good, "Yes, the ones you no longer open.")
        case .documents: ("~/Documents", "What you write and keep. Many apps save here first.", "You, and your apps.", .good, "Yes. All of it is yours to sort.")
        case .pictures: ("~/Pictures", "Your pictures. macOS keeps the Photos library to itself: it is only counted if you allowed it.", "You, and Photos.", .good, "Yes. For the Photos library, use Photos.")
        case .downloads: ("~/Downloads", "What you saved from the web, or received.", "Your browser, and you.", .good, "Yes. All of it is yours to sort.")
        case .code: ("Your projects, in any folder", "Code, with the build files and the copies that tools make next to it.", "You, and your tools.", .good, "Yes, the finished ones. What exists only here stays.")
        case .music: ("~/Music", "Songs and recordings.", "You, and Music.", .good, "Yes. For the songs of Music, use Music.")
        case .desktop: ("~/Desktop", "What is on your desktop.", "You. Screenshots land here too.", .good, "Yes. All of it is yours to sort.")
        case .home: ("~", "Everything else in your home folder.", "You, and your apps.", .good, "Yes, when you know what it is.")
        case .appData: ("~/Library/Application Support", "What each app needs to work: messages, libraries, settings. macOS keeps some of it to itself: that part is not counted.", "Your apps.", .warning, "Only from the app itself. It may hold things you made.")
        case .temporary: ("/private/tmp", "A place for things that should not last. AI tools build copies of your projects here, and often leave them behind.", "Your apps and tools.", .good, "Yes, when no app is using them.")
        case .tools: ("Hidden folders of your home", "Where command line tools and AI tools keep their things: conversations, skills, models, downloads.", "Your tools.", .good, "Yes, one by one. AI and dev says what each one is.")
        case .caches: ("~/Library/Caches", "Copies that apps keep to go faster.", "Your apps.", .good, "Yes, apps make them again. Clean does it for you.")
        case .homebrew: ("/opt/homebrew", "Command line tools, and what they need to run.", "You, or an AI tool, with Homebrew.", .good, "Yes. Dustpaw asks Homebrew to do it.")
        case .macOS: ("/System", "The system itself.", "Apple.", .busy, "No. macOS keeps it locked.")
        }
    }
    func folder(_ home: URL) -> URL? {
        switch self {
        case .code, .tools: nil
        case .home: home
        case .homebrew: ["/opt/homebrew", "/usr/local/Homebrew"].map { URL(fileURLWithPath: $0) }.first(where: \.isThere)
        default: words.place.map { URL(fileURLWithPath: $0.hasPrefix("~/") ? home.path + $0.dropFirst() : $0) }
        }
    }
}

// MARK: what no other page lists

/// Folders that apps and tools fill on their own. Dustpaw says what they weigh, and touches none.
private struct KeptList: View {
    let block: Block
    let map: RoomMap
    @Environment(FilesModel.self) private var files
    var body: some View {
        let wanted = Set(block.things), pieces = ((files.scan?.pieces ?? []) + (files.hidden?.pieces ?? [])).filter { wanted.contains($0.path) }
        BrowseView(Listing(value: "Last change", things: "folders", empty: .init(icon: .folderOpen, title: "Nothing left here"), entries: pieces.map { piece in
            Entry(id: piece.path, name: (piece.path as NSString).lastPathComponent, detail: files.folder(of: piece.path), value: shortDay(piece.changed), order: piece.changed.timeIntervalSince1970, size: map.kept[piece.path].map(Double.init))
        })) { entry in
            if let piece = pieces.first(where: { $0.path == entry.id }) {
                Facts([("Size", bytes(Double(map.kept[piece.path] ?? piece.bytes))), ("Last change", date(piece.changed)), ("Where", files.folder(of: piece.path))])
                Text("Only what made it knows if it can go.").font(Theme.caption).foregroundStyle(Theme.secondary)
                FileButtons(url: URL(fileURLWithPath: piece.path), openTitle: nil, missing: { files.forget([piece.path]) }, remove: nil)
            }
        }
    }
}

private struct SoughtKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    /// The line a list opens on.
    var sought: String? { get { self[SoughtKey.self] } set { self[SoughtKey.self] = newValue } }
    /// More than 0: a list opens on what has an update.
    var updatesAsked: Int { get { self[UpdatesAskedKey.self] } set { self[UpdatesAskedKey.self] = newValue } }
}
private struct UpdatesAskedKey: EnvironmentKey { static let defaultValue = 0 }
