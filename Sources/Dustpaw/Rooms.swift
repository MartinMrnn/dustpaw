import Foundation

/// A place of the Mac, in the order they are shown.
enum Room: String, CaseIterable, Sendable {
    case movies = "Movies", applications = "Applications", documents = "Documents", pictures = "Pictures", downloads = "Downloads", code = "Code", music = "Music", desktop = "Desktop", home = "Home folder"
    case appData = "App data", temporary = "Temporary", tools = "AI and tools", caches = "Caches", homebrew = "Homebrew", macOS = "macOS"

    /// Not shown by the Finder.
    var isHidden: Bool { [.appData, .temporary, .tools, .caches, .homebrew, .macOS].contains(self) }

    /// Another page lists what is in it.
    var door: Model.Place? {
        switch self {
        case .code: .init(page: .dev, trail: [DevBlocks.Family.projects.rawValue])
        case .temporary: .init(page: .dev, trail: [DevBlocks.Family.projects.rawValue, DevBlocks.Opens.temporary.rawValue])
        case .homebrew: .init(page: .dev, trail: [DevBlocks.Family.tools.rawValue, "\(DevBlocks.Opens.tools.rawValue) \(Program.Installer.homebrew.rawValue)"])
        case .tools: .init(page: .dev, trail: [])
        case .caches: .init(page: .clean, trail: [])
        default: nil
        }
    }

    /// All projects are in one room, as long as the Finder shows them.
    init(_ path: String, home: URL, isProject: Bool = false) {
        guard path.hasPrefix(home.path + "/") else {
            let path = path.hasPrefix("/private/") ? String(path.dropFirst(8)) : path
            self = path.hasPrefix("/opt/homebrew/") ? .homebrew : path.contains(/^\/var\/folders\/[^\/]+\/[^\/]+\/C\//) ? .caches : path.hasPrefix("/tmp/") || path.hasPrefix("/var/folders/") ? .temporary : .tools
            return
        }
        let words = path.dropFirst(home.path.count + 1).split(separator: "/", maxSplits: 2)
        if words[0].hasPrefix(".") { self = .tools }
        else if words[0] == "Library" { self = words.count > 1 && words[1] == "Caches" ? .caches : words.count > 1 && words[1] == "Application Support" ? .appData : .tools }
        else if isProject { self = .code }
        else { self = words.count == 1 ? .home : [.movies, .applications, .documents, .pictures, .downloads, .music, .desktop].first { $0.rawValue == words[0] } ?? .home }
    }
}

/// Whether something is in one of these folders. Each folder on the way is asked about once.
struct Inside {
    let folders: Set<String>, root: String
    private var known: [Substring: Bool] = [:]
    init(_ folders: Set<String>, under root: URL) { (self.folders, self.root) = (folders, root.path) }

    mutating func holds(_ path: String) -> Bool { folders.contains(path) || path.lastIndex(of: "/").map { isIn(path[..<$0]) } ?? false }
    private mutating func isIn(_ folder: Substring) -> Bool {
        guard folder.count > root.count, let slash = folder.lastIndex(of: "/") else { return false }
        if let answer = known[folder] { return answer }
        let answer = folders.contains(String(folder)) || isIn(folder[..<slash])
        known[folder] = answer
        return answer
    }
}

/// All that was read for the other pages, by where it is.
struct RoomMap: Equatable, Sendable {
    struct Name: Identifiable, Equatable, Sendable {
        let id: String, name: String, room: Room, bytes: Int
        /// Which of the copies it is.
        var part: String?
    }

    /// One part for each room, with all it weighs.
    let root: Block
    /// What opens here. Behind the door of a room, only the folders that no other page lists.
    let inside: Block
    /// The apps that fill a hidden room the most, by their path.
    private(set) var faces: [Room: [String]] = [:]
    /// The folders that no other page lists, with what they weigh here.
    let kept: [String: Int]
    /// The biggest first.
    private let names: [Name]
    static let folders = "kept"

    /// Before anything is read.
    static let unread = RoomMap([], [], [], [], home: URL(fileURLWithPath: "/"))

    func block(_ room: Room) -> Block? { root.parts.first { $0.id == room.rawValue } }

    /// `names` are those of `things`. `held` is what else is weighed on its own, by its path: the folder around it weighs less.
    init(_ files: [FileItem], _ apps: [AppItem], _ things: [DevBlocks.Thing], _ pieces: [Piece], leftovers: [Leftover] = [], names known: [String: String] = [:], held: [String: Int] = [:], bundles: [String: String] = [:], home: URL, now: Date = .now) {
        struct Share { var files: [FileItem] = [], things: [DevBlocks.Thing] = [], kept: [(id: String, bytes: Int, state: Block.State)] = [] }
        var rooms: [Room: Share] = [:], names: [Name] = []
        func last(_ path: String) -> String { (path as NSString).lastPathComponent }

        // What the Finder hides is weighed whole, folder by folder. A tool may be where the Finder shows it.
        var counted = Inside(Set(pieces.filter { $0.kind != .file }.map(\.path) + leftovers.map(\.path)).union(held.keys), under: home)
        for file in files where !counted.holds(file.path) {
            let room = Room(file.path, home: home)
            guard !room.isHidden else { continue }
            rooms[room, default: Share()].files.append(file)
            names.append(Name(id: file.path, name: last(file.path), room: room, bytes: file.size))
        }
        for thing in things {
            let room: Room = switch thing.family { case .projects: Room(thing.id, home: home, isProject: true); case .tools where thing.group.name == Program.Installer.homebrew.rawValue: .homebrew; case .languages where thing.id.contains("/Cellar/"): .homebrew; default: .tools }
            rooms[room, default: Share()].things.append(thing)
            if let name = known[thing.id] { names.append(Name(id: thing.id, name: name, room: room, bytes: thing.bytes, part: thing.family == .projects && last(thing.id) != name ? last(thing.id) : nil)) }
        }

        func around(_ path: String) -> UnfoldFirstSequence<String> { sequence(first: (path as NSString).deletingLastPathComponent) { $0.count > 1 ? ($0 as NSString).deletingLastPathComponent : nil } }
        let done = Dictionary(leftovers.map { ($0.path, $0) }) { first, _ in first }, all = Set(pieces.map(\.path))
        var kept: [String: Int] = [:]
        for piece in pieces where done[piece.path] == nil && (piece.kind != .file || Room(piece.path, home: home).isHidden) {
            // A temporary folder is weighed with all it holds, and a finished project with its build files.
            if around(piece.path).contains(where: { folder in done[folder].map { $0.kind == .temporary || piece.kind == .build && $0.state == .unused } ?? false }) { continue }
            kept[piece.path] = piece.bytes
        }
        for (path, bytes) in held { if let folder = around(path).first(where: all.contains), let own = kept[folder] { kept[folder] = max(0, own - bytes) } }
        for (path, bytes) in kept {
            let room = Room(path, home: home, isProject: true)
            rooms[room, default: Share()].kept.append((path, bytes, .unknown))
            names.append(Name(id: path, name: last(path), room: room, bytes: bytes))
        }
        names += apps.map { Name(id: $0.path, name: String(last($0.path).dropLast(4)), room: .applications, bytes: $0.size) }

        root = Block(id: "places", name: "Files", noun: "item", parts: Room.allCases.map { room in
            let own = rooms[room] ?? Share(), dev = DevBlocks.tree(own.things, .family).parts
            let doors: [Block] = dev.flatMap { family in family.parts.map { part in var one = part; one.door = .init(page: .dev, trail: [family.id, part.id]); return one } }
            var parts = FileBlocks.tree(own.files, apps: room == .applications ? apps : [], home: home, now: now).parts + (room == .tools ? dev : doors)
            if !own.kept.isEmpty { parts.append(Block(id: Self.folders, name: parts.isEmpty ? room.rawValue : room == .tools ? "Hidden folders" : "Other folders", icon: .folder, noun: "folder", things: own.kept)) }
            var block = Block(id: room.rawValue, name: room.rawValue, noun: "item", parts: parts.sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) })
            block.isPersonal = !block.parts.isEmpty && block.parts.allSatisfy(\.isPersonal)
            return block
        })
        inside = Block(id: "places", name: "Files", noun: "item", parts: root.parts.map { room in
            guard Room(rawValue: room.id)?.door != nil else { return room }
            return Block(id: room.id, name: room.name, noun: room.noun, parts: room.parts.filter { $0.id == Self.folders })
        })
        let paths = Dictionary(apps.map { (last($0.path).dropLast(4).lowercased(), $0.path) }) { first, _ in first }
        for room in [Room.appData, .caches] {
            let found = (rooms[room]?.kept ?? []).sorted { ($0.bytes, $1.id) > ($1.bytes, $0.id) }.compactMap { paths[last($0.id).lowercased()] ?? bundles[last($0.id)] }
            faces[room] = Array(found.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.prefix(3))
        }
        self.kept = kept
        let sizes = Dictionary(uniqueKeysWithValues: root.parts.map { ($0.id, $0.bytes) })
        // A room comes before what is in it.
        self.names = Room.allCases.compactMap { room in sizes[room.rawValue].map { Name(id: room.rawValue, name: room.rawValue, room: room, bytes: $0) } } + names.sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) }
    }

    /// shortcut: the biggest 40, more when someone misses one.
    func find(_ words: String) -> [Name] {
        let words = words.trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? [] : Array(names.lazy.filter { $0.name.localizedStandardContains(words) }.prefix(40))
    }
}

extension Block {
    /// The way to the list that holds this thing.
    func trail(to thing: String) -> [String]? {
        if things.contains(thing) { return [] }
        for part in parts where part.door == nil { if let rest = part.trail(to: thing) { return [part.id] + rest } }
        return nil
    }
}

/// What each room weighed, one line a day: to say what grew.
struct MapDays: Codable, Equatable, Sendable {
    private var days: [String: [String: Int]] = [:]
    private static let format = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()

    mutating func keep(_ map: RoomMap, on date: Date) {
        days[date.formatted(Self.format)] = Dictionary(uniqueKeysWithValues: map.root.parts.map { ($0.id, $0.bytes) })
        for old in days.keys.sorted().dropLast(60) { days[old] = nil }
    }
    /// Those of the last day.
    var rooms: Set<Room>? { days.max { $0.key < $1.key }.map { Set($0.value.keys.compactMap(Room.init(rawValue:))) } }
    /// Since a week ago, or the first day that was kept. A room that was empty may only have been closed to Dustpaw.
    func grown(_ room: Room, _ map: RoomMap, now: Date = .now) -> (bytes: Int, since: Date)? {
        let today = now.formatted(Self.format), week = (now - 7 * 86400).formatted(Self.format)
        let known = days.keys.filter { $0 < today && days[$0]?[room.rawValue] ?? 0 > 0 }.sorted()
        guard let day = known.last(where: { $0 <= week }) ?? known.first, let since = try? Date(day, strategy: Self.format), let bytes = map.block(room)?.bytes else { return nil }
        let more = bytes - days[day]![room.rawValue]!
        return more >= 100_000_000 ? (more, since) : nil
    }
}

/// Where each room is on the screen. It follows from which rooms there are, never from what they weigh: people find them again.
struct Floor: Equatable {
    /// What the Finder shows, then what it hides.
    let blocks: [CGRect]
    private(set) var rooms: [Room: CGRect] = [:]
    static let title = 30.0, gap = 8.0

    init(_ all: Set<Room>, in size: CGSize) {
        let upper = ((size.height - 12) * 0.53).rounded()
        blocks = [CGRect(x: 0, y: 0, width: size.width, height: upper), CGRect(x: 0, y: upper + 12, width: size.width, height: size.height - upper - 12)]
        var rooms: [Room: CGRect] = [:]
        /// Side by side, or one over the other. Without its rooms, a part leaves its place.
        indirect enum Part {
            case room(Room), row([(Part, Double)]), column([(Part, Double)])
            func isThere(_ all: Set<Room>) -> Bool { switch self { case .room(let room): all.contains(room); case .row(let parts), .column(let parts): parts.contains { $0.0.isThere(all) } } }
        }
        func place(_ part: Part, _ frame: CGRect) {
            switch part {
            case .room(let room): rooms[room] = frame
            case .row(let parts), .column(let parts):
                let isRow = if case .row = part { true } else { false }
                let shown = parts.filter { $0.0.isThere(all) }, total = shown.reduce(0) { $0 + $1.1 }, space = (isRow ? frame.width : frame.height) - Double(shown.count - 1) * Self.gap
                var start = isRow ? frame.minX : frame.minY
                for (index, one) in shown.enumerated() {
                    let end = index == shown.count - 1 ? (isRow ? frame.maxX : frame.maxY) : (start + space * one.1 / total).rounded()
                    place(one.0, isRow ? CGRect(x: start, y: frame.minY, width: end - start, height: frame.height) : CGRect(x: frame.minX, y: start, width: frame.width, height: end - start))
                    start = end + Self.gap
                }
            }
        }
        /// A thin one, always at the bottom of its block.
        func fill(_ block: CGRect, _ part: Part, strip: Room) {
            var inside = CGRect(x: block.minX + 10, y: block.minY + Self.title, width: block.width - 20, height: block.height - Self.title - 10)
            if all.contains(strip) { rooms[strip] = CGRect(x: inside.minX, y: inside.maxY - 34, width: inside.width, height: 34); inside.size.height -= 34 + Self.gap }
            place(part, inside)
        }
        fill(blocks[0], .row([(.room(.movies), 0.34), (.column([(.row([(.room(.applications), 1.2), (.room(.documents), 1.1), (.room(.pictures), 0.95)]), 1), (.row([(.room(.downloads), 1.15), (.room(.code), 0.87), (.room(.music), 0.8), (.room(.desktop), 0.98)]), 1)]), 0.66)]), strip: .home)
        fill(blocks[1], .row([(.room(.appData), 0.3), (.room(.temporary), 0.26), (.column([(.room(.tools), 1), (.row([(.room(.caches), 1.05), (.room(.homebrew), 0.95)]), 1)]), 0.44)]), strip: .macOS)
        self.rooms = rooms
    }

    /// The closest one that way.
    func next(from room: Room?, _ arrow: Shelf.Arrow) -> Room? {
        guard let from = room.flatMap({ rooms[$0] }) else { return Room.allCases.first { rooms[$0] != nil } }
        func gap(_ to: CGRect) -> (Double, Double)? {
            let ahead = switch arrow { case .left: from.minX - to.maxX; case .right: to.minX - from.maxX; case .up: from.minY - to.maxY; case .down: to.minY - from.maxY }
            guard ahead >= 0 else { return nil }
            let isSide = arrow == .left || arrow == .right
            let aside = isSide ? max(0, to.minY - from.maxY, from.minY - to.maxY) : max(0, to.minX - from.maxX, from.minX - to.maxX)
            return (ahead + aside * 4, isSide ? to.minY : abs(to.minX - from.minX))
        }
        return Room.allCases.compactMap { one in rooms[one].flatMap(gap).map { (one, $0) } }.min { $0.1 < $1.1 }?.0
    }
}
