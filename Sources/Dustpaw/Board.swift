import Foundation

/// What the Overview can show, in the order of the library.
enum WidgetKind: String, CaseIterable {
    case processor, memory, disk, network, battery, processes, temperature, graphics, appMemory, diskActivity, category, sources, age, bluetooth, uptime, cleanup

    var name: String {
        switch self {
        case .processor: "Processor"
        case .memory: "Memory"
        case .disk: "Disk"
        case .network: "Network"
        case .battery: "Battery"
        case .processes: "Busiest processes"
        case .temperature: "Temperature"
        case .graphics: "Graphics"
        case .appMemory: "Memory by app"
        case .diskActivity: "Disk activity"
        case .category: "Disk by category"
        case .sources: "Apps by source"
        case .age: "Mac age"
        case .bluetooth: "Bluetooth"
        case .uptime: "Uptime"
        case .cleanup: "Last cleanup"
        }
    }
    /// A small widget takes one place, a medium one takes two.
    var sizes: ClosedRange<Int> { self == .uptime || self == .age ? 1...1 : 1...2 }
}

/// Three rows of four places. The list is the whole state: each widget goes, in turn, to the first place where it fits.
struct Board: Equatable {
    struct Tile: Equatable { let widget: WidgetKind; var size: Int }
    struct Place: Equatable {
        let column: Int, row: Int, size: Int
        /// In places, from the top left corner of the board.
        var center: CGPoint { CGPoint(x: Double(column) + Double(size) / 2, y: Double(row) + 0.5) }
    }
    static let columns = 4, rows = 3

    var tiles: [Tile]

    /// The first board. The last two only fill the places of what this Mac cannot show, such as a battery.
    static func standard(canShow: (WidgetKind) -> Bool) -> Board {
        let wanted: KeyValuePairs<WidgetKind, Int> = [.age: 1, .disk: 2, .battery: 1, .appMemory: 2, .memory: 2, .temperature: 1, .processor: 2, .uptime: 1, .processes: 2, .cleanup: 1]
        return wanted.reduce(into: Board(tiles: [])) { board, next in
            let more = Board(tiles: board.tiles + [Tile(widget: next.key, size: next.value)])
            if canShow(next.key), more.fits { board = more }
        }
    }

    /// Enough places is enough: a small one always fills the gap a medium one left, so the order never matters.
    var fits: Bool { tiles.reduce(0) { $0 + $1.size } <= Self.columns * Self.rows }

    var places: [WidgetKind: Place] {
        var taken = Set<Int>(), places: [WidgetKind: Place] = [:]
        for tile in tiles {
            let free = (0..<Self.columns * Self.rows).first { spot in
                spot % Self.columns + tile.size <= Self.columns && (spot..<spot + tile.size).allSatisfy { !taken.contains($0) }
            }
            guard let free else { continue }
            taken.formUnion(free..<free + tile.size)
            places[tile.widget] = Place(column: free % Self.columns, row: free / Self.columns, size: tile.size)
        }
        return places
    }

    func rank(of widget: WidgetKind) -> Int? { tiles.firstIndex { $0.widget == widget } }

    // MARK: changes, nil when there is no room or nothing to change

    func adding(_ widget: WidgetKind) -> Board? {
        let new = Board(tiles: tiles + [Tile(widget: widget, size: 1)])
        return new.fits && rank(of: widget) == nil ? new : nil
    }

    func removing(_ widget: WidgetKind) -> Board { Board(tiles: tiles.filter { $0.widget != widget }) }

    /// The others make room: it stays as close as possible to where it is.
    func resizing(_ widget: WidgetKind, to size: Int) -> Board? {
        guard let place = places[widget], widget.sizes.contains(size), size != place.size else { return nil }
        let column = min(place.column, Self.columns - size)
        let (new, out) = dropping(Tile(widget: widget, size: size), at: CGPoint(x: Double(column) + Double(size) / 2, y: place.center.y))
        return out.isEmpty ? new : nil
    }

    /// A card whose corner is pulled to `width`: how wide it gets, and its size if the button is released there. Past the last size, it resists.
    static func stretch(to width: Double, small: Double, medium: Double, canGrow: Bool) -> (width: Double, size: Int) {
        let widest = canGrow ? medium : small, nearest = min(widest, max(small, width)), past = width - nearest
        return (nearest + (past < 0 ? -18 : 18) * (1 - exp(-abs(past) / 60)), nearest > (small + medium) / 2 ? 2 : 1)
    }

    /// One step earlier or later. Some steps only change the list: it goes on until something moves on the board.
    func moving(_ widget: WidgetKind, by step: Int) -> Board? {
        guard let rank = rank(of: widget) else { return nil }
        for other in stride(from: rank + step, through: step < 0 ? 0 : tiles.count - 1, by: step) {
            var new = self
            new.tiles.insert(new.tiles.remove(at: rank), at: other)
            if new.places != places { return new }
        }
        return nil
    }

    /// One row up or down.
    func moving(_ widget: WidgetKind, rows: Int) -> Board? {
        guard let rank = rank(of: widget), let place = places[widget], (0..<Self.rows).contains(place.row + rows) else { return nil }
        let new = dropping(tiles[rank], at: CGPoint(x: place.center.x, y: place.center.y + Double(rows))).board
        return new.places == places ? nil : new
    }

    /// The tile at the free place nearest to `point`. On a full board, the nearest widgets give way.
    func dropping(_ tile: Tile, at point: CGPoint) -> (board: Board, out: [WidgetKind]) {
        var rest = removing(tile.widget), out: [WidgetKind] = [], rank = rank(of: tile.widget) ?? rest.tiles.count
        let places = rest.places
        /// From the point to the edge of a widget, then to its middle.
        func distance(_ widget: WidgetKind) -> Double {
            guard let place = places[widget] else { return .infinity }
            let x = max(0, abs(point.x - place.center.x) - Double(place.size) / 2), y = max(0, abs(point.y - place.center.y) - 0.5)
            return hypot(x, y) + hypot(point.x - place.center.x, point.y - place.center.y) / 1000
        }
        for victim in rest.tiles.map(\.widget).sorted(by: { distance($0) < distance($1) }) where !Board(tiles: rest.tiles + [tile]).fits {
            rank = rest.rank(of: victim) ?? rank
            rest = rest.removing(victim)
            out.append(victim)
        }
        let options = (0...rest.tiles.count).map { at in
            var new = rest
            new.tiles.insert(tile, at: at)
            let center = new.places[tile.widget]?.center ?? .zero
            return (board: new, distance: hypot(center.x - point.x, center.y - point.y), shift: abs(at - rank))
        }
        // Several orders can lead to the same place: the one that moves the others least.
        return (options.min { ($0.distance, $0.shift) < ($1.distance, $1.shift) }!.board, out)
    }

    // MARK: between two launches

    var saved: [String] { tiles.map { "\($0.widget.rawValue) \($0.size)" } }

    /// Skips what this version does not know. nil when nothing in it makes sense.
    init?(saved: [String]) {
        tiles = []
        for line in saved {
            let parts = line.split(separator: " ")
            guard parts.count == 2, let widget = WidgetKind(rawValue: String(parts[0])), let size = Int(parts[1]), widget.sizes.contains(size), rank(of: widget) == nil else { continue }
            tiles.append(Tile(widget: widget, size: size))
            if !fits { tiles.removeLast() }
        }
        if tiles.isEmpty, !saved.isEmpty { return nil }
    }
    init(tiles: [Tile]) { self.tiles = tiles }
}
