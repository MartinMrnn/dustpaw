import Foundation

/// What the Overview can show, in the order of the library.
enum WidgetKind: String, CaseIterable {
    case processor, memory, appMemory, processes, graphics, temperature
    case disk, category, sources, diskActivity, cleanup
    case network, speed, bluetooth
    case battery, age, uptime

    var name: String {
        switch self {
        case .processor: "Processor"
        case .memory: "Memory"
        case .disk: "Disk"
        case .network: "Network"
        case .speed: "Speed test"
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
    var group: WidgetGroup {
        switch self {
        case .processor, .memory, .appMemory, .processes, .graphics, .temperature: .performance
        case .disk, .category, .sources, .diskActivity, .cleanup: .storage
        case .network, .speed, .bluetooth: .connections
        case .battery, .age, .uptime: .mac
        }
    }
    /// A small widget takes one place, a medium one takes two.
    var sizes: ClosedRange<Int> { self == .uptime || self == .age ? 1...1 : 1...2 }
}

/// The parts of the library.
enum WidgetGroup: String, CaseIterable { case performance = "Performance", storage = "Storage", connections = "Connections", mac = "This Mac" }

/// Three rows of four places. Each widget keeps its own: an empty place stays empty, wherever it is.
struct Board: Equatable {
    struct Place: Equatable {
        /// From 0, at the top left, to 11, in reading order. A medium widget also takes the next one.
        let spot: Int, size: Int
        var column: Int { spot % columns }
        var row: Int { spot / columns }
        /// In places, from the top left corner of the board.
        var center: CGPoint { CGPoint(x: Double(column) + Double(size) / 2, y: Double(row) + 0.5) }
        func overlaps(_ other: Place) -> Bool { spot < other.spot + other.size && other.spot < spot + size }
        func distance(to point: CGPoint) -> Double { hypot(center.x - point.x, center.y - point.y) }
        /// Never across two rows.
        static func all(_ size: Int) -> [Place] { (0..<columns * rows).map { Place(spot: $0, size: size) }.filter { $0.column + size <= columns } }
    }
    static let columns = 4, rows = 3

    var places: [WidgetKind: Place]
    var widgets: [WidgetKind] { places.sorted { $0.value.spot < $1.value.spot }.map(\.key) }

    /// The first board. The last two only fill the places of what this Mac cannot show, such as a battery.
    static func standard(canShow: (WidgetKind) -> Bool) -> Board {
        let wanted: KeyValuePairs<WidgetKind, Int> = [.age: 1, .disk: 2, .battery: 1, .appMemory: 2, .category: 2, .temperature: 1, .processor: 2, .uptime: 1, .processes: 2, .cleanup: 1]
        return wanted.reduce(into: Board(places: [:])) { if canShow($1.key), let more = $0.adding($1.key, size: $1.value) { $0 = more } }
    }

    // MARK: changes, nil when there is no room or nothing to change

    /// At that spot if it is free, or else at the first one that is.
    func adding(_ widget: WidgetKind, size: Int = 1, at spot: Int? = nil) -> Board? {
        let free = Place.all(size).filter { !places.values.contains(where: $0.overlaps) }
        guard places[widget] == nil, let place = free.first(where: { $0.spot == spot }) ?? free.first else { return nil }
        return Board(places: places.merging([widget: place]) { $1 })
    }

    func removing(_ widget: WidgetKind) -> Board { Board(places: places.filter { $0.key != widget }) }

    /// Its neighbour makes room: it stays as close as possible to where it is.
    func resizing(_ widget: WidgetKind, to size: Int) -> Board? {
        guard let place = places[widget], widget.sizes.contains(size), size != place.size else { return nil }
        let column = min(place.column, Self.columns - size)
        let (new, out) = dropping(widget, size: size, at: CGPoint(x: Double(column) + Double(size) / 2, y: place.center.y))
        return out.isEmpty ? new : nil
    }

    /// A card whose corner is pulled to `width`: how wide it gets, and its size if the button is released there. Past the last size, it resists.
    static func stretch(to width: Double, small: Double, medium: Double, canGrow: Bool) -> (width: Double, size: Int) {
        let widest = canGrow ? medium : small, nearest = min(widest, max(small, width)), past = width - nearest
        return (nearest + (past < 0 ? -18 : 18) * (1 - exp(-abs(past) / 60)), nearest > (small + medium) / 2 ? 2 : 1)
    }

    /// The next place in that direction where it can stand.
    func moving(_ widget: WidgetKind, columns: Int = 0, rows: Int = 0) -> Board? {
        guard let place = places[widget] else { return nil }
        var column = place.column + columns, row = place.row + rows
        while (0...Self.columns - place.size).contains(column), (0..<Self.rows).contains(row) {
            if let new = removing(widget).placing(widget, Place(spot: row * Self.columns + column, size: place.size)) { return new }
            column += columns
            row += rows
        }
        return nil
    }

    /// The widget at the place nearest to `point`. On a full board, the nearest ones give way.
    func dropping(_ widget: WidgetKind, size: Int, at point: CGPoint) -> (board: Board, out: [WidgetKind]) {
        var rest = removing(widget), out: [WidgetKind] = []
        /// From the point to the edge of a widget, then to its middle.
        func distance(_ widget: WidgetKind) -> Double {
            guard let place = places[widget] else { return .infinity }
            return hypot(max(0, abs(point.x - place.center.x) - Double(place.size) / 2), max(0, abs(point.y - place.center.y) - 0.5)) + place.distance(to: point) / 1000
        }
        for victim in rest.widgets.sorted(by: { distance($0) < distance($1) }) where rest.places.values.reduce(size, { $0 + $1.size }) > Self.columns * Self.rows {
            rest = rest.removing(victim)
            out.append(victim)
        }
        // The nearest place always works, or the one next to it: checked on every possible board.
        let board = Place.all(size).sorted { $0.distance(to: point) < $1.distance(to: point) }.lazy.compactMap { rest.placing(widget, $0) }.first
        return (board ?? self, board == nil ? [] : out)
    }

    /// The widget exactly there. What it covers steps aside: as few widgets as possible, then as near as possible.
    private func placing(_ widget: WidgetKind, _ place: Place) -> Board? {
        for most in 0...places.count {
            var best: (board: Board, way: Double)?
            func settle(_ fixed: [WidgetKind: Place], _ loose: Board, _ moves: Int, _ way: Double) {
                if let best, way >= best.way { return }
                guard let next = loose.widgets.first(where: { fixed.values.contains(where: loose.places[$0]!.overlaps) }) else {
                    best = (Board(places: fixed.merging(loose.places) { $1 }), way)
                    return
                }
                guard moves < most, let old = loose.places[next] else { return }
                for new in Place.all(old.size) where !fixed.values.contains(where: new.overlaps) {
                    settle(fixed.merging([next: new]) { $1 }, loose.removing(next), moves + 1, way + new.distance(to: old.center))
                }
            }
            settle([widget: place], self, 0, 0)
            if let best { return best.board }
        }
        return nil
    }

    // MARK: between two launches

    /// A line for each widget: its name, its size, its spot.
    var saved: [String] { widgets.map { "\($0.rawValue) \(places[$0]!.size) \(places[$0]!.spot)" } }

    /// Skips what this version does not know. nil when nothing in it makes sense.
    init?(saved: [String]) {
        self.init(places: [:])
        for line in saved {
            let parts = line.split(separator: " ")
            guard (2...3).contains(parts.count), let widget = WidgetKind(rawValue: String(parts[0])), let size = Int(parts[1]), widget.sizes.contains(size) else { continue }
            // Until 1.4.1, a line had no spot: each widget went to the first free one.
            self = adding(widget, size: size, at: parts.count == 3 ? Int(parts[2]) : nil) ?? self
        }
        if places.isEmpty, !saved.isEmpty { return nil }
    }
    init(places: [WidgetKind: Place]) { self.places = places }
}
