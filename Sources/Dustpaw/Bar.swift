import Foundation

/// What the menu bar panel can show, in the order of its library. The names are the ones that are saved.
enum BarWidget: String, CaseIterable, Sendable {
    case storage, memory, processor, battery, network, devices
    case speed, wipe, screenOff

    /// Two tiles or two buttons share a row.
    enum Shape { case dial, tile, button }
    var shape: Shape { self == .speed ? .dial : self == .wipe || self == .screenOff ? .button : .tile }
    /// Next to another one. Alone, a tile or a button takes the whole row.
    var size: CGSize { CGSize(width: shape == .dial ? Bar.width : (Bar.width - 10) / 2, height: shape == .dial ? Bar.dial : shape == .tile ? Bar.tile : Bar.button) }
    /// Something to use, and not a figure to look at.
    var isTool: Bool { shape != .tile }

    var name: String {
        switch self {
        case .storage: "Storage"
        case .memory: "Memory"
        case .processor: "Processor"
        case .battery: "Battery"
        case .network: "Network"
        case .devices: "Devices"
        case .speed: "Speed test"
        case .wipe: "Wipe"
        case .screenOff: "Screen off"
        }
    }
    /// In the library, next to it.
    var words: String {
        switch self {
        case .storage: "The room left on your Mac. A click opens the other disks, to eject them."
        case .memory: "How much is in use. A click opens the apps that use it."
        case .processor: "Its heat, and how busy it is. A click opens the apps behind it."
        case .battery: "What is left, and for how long. A click opens its health."
        case .network: "What comes in and goes out, live. A click opens the curve and your address."
        case .devices: "The first of your mouse, keyboard or headphones to run out."
        case .speed: "Download, upload, latency, and what they are good for."
        case .wipe: "A black screen and a quiet keyboard for 30 seconds, to clean them."
        case .screenOff: "The screen goes dark, your Mac goes on. Goes well with Keep awake."
        }
    }
}

/// The widgets of the panel, in reading order. "Keep awake" is always under them: it is not one of them.
struct Bar: Equatable {
    var widgets: [BarWidget]
    static let standard = Bar(widgets: [.speed, .storage, .memory, .processor, .battery])

    // MARK: where each one is

    static let width = 292.0, tile = 90.0, button = 40.0, dial = 234.0
    /// What the panel adds to its widgets: the margins and the last line.
    static let around = 62.0

    /// One alone takes the whole row: never a hole.
    private var rows: [[BarWidget]] {
        widgets.reduce(into: []) { rows, widget in
            if let last = rows.last, last.count == 1, widget.shape != .dial, last[0].shape == widget.shape { rows[rows.count - 1].append(widget) } else { rows.append([widget]) }
        }
    }
    private var layout: (frames: [BarWidget: CGRect], awake: Double) {
        var frames: [BarWidget: CGRect] = [:], top = 0.0, wasDial = false
        for row in rows {
            let shape = row[0].shape, size = row[0].size
            // The dial has no edge of its own: a little more air.
            if !frames.isEmpty { top += wasDial || shape == .dial ? 12 : 10 }
            for (column, widget) in row.enumerated() { frames[widget] = CGRect(x: Double(column) * (Double(size.width) + 10), y: top, width: row.count == 1 ? Self.width : size.width, height: size.height) }
            top += size.height
            wasDial = shape == .dial
        }
        return (frames, frames.isEmpty ? 0 : top + (wasDial ? 12 : 10))
    }
    /// From the top left corner of the first one.
    var frames: [BarWidget: CGRect] { layout.frames }
    /// The top of "Keep awake".
    var awake: Double { layout.awake }
    var height: Double { awake + Self.button }
    /// How much of it a screen shows at once. Past that, it scrolls.
    func room(on screen: Double) -> Double { min(height, screen - 14 - Self.around) }

    // MARK: changes

    func removing(_ widget: BarWidget) -> Bar { Bar(widgets: widgets.filter { $0 != widget }) }
    func adding(_ widget: BarWidget) -> Bar { widgets.contains(widget) ? self : Bar(widgets: widgets + [widget]) }
    /// With the widget at each place it can take.
    private func places(for widget: BarWidget) -> [Bar] {
        let rest = removing(widget).widgets
        return (0...rest.count).map { Bar(widgets: rest[..<$0] + [widget] + rest[$0...]) }
    }
    /// The tallest it gets while the widget looks for its place.
    func tallest(with widget: BarWidget) -> Double {
        places(for: widget).compactMap { $0.frames[widget] }.map { dropping(widget, at: CGPoint(x: $0.midX, y: $0.midY)).height }.max() ?? height
    }
    /// The widget at the place nearest to `point`. Two orders can put it there: the one of now stays, or else a pair is not parted.
    func dropping(_ widget: BarWidget, at point: CGPoint) -> Bar {
        func rank(_ bar: Bar) -> (Double, Double) {
            let distance = bar.frames[widget].map { hypot(Double($0.midX - point.x), Double($0.midY - point.y)) } ?? .infinity
            return (distance, bar == self ? 0 : bar.height)
        }
        return places(for: widget).map { ($0, rank($0)) }.min { $0.1 < $1.1 }?.0 ?? self
    }
    /// One place before or after. Nil at both ends.
    func moving(_ widget: BarWidget, by step: Int) -> Bar? {
        guard let rank = widgets.firstIndex(of: widget), widgets.indices.contains(rank + step) else { return nil }
        return places(for: widget)[rank + step]
    }
    /// The nearest place in the row above or under.
    func moving(_ widget: BarWidget, rows: Int) -> Bar? {
        guard let rank = widgets.firstIndex(of: widget), let top = frames[widget]?.minY else { return nil }
        let all = places(for: widget), way = rows < 0 ? Array(all[..<rank].reversed()) : Array(all[(rank + 1)...])
        return way.first { bar in bar.frames[widget].map { rows < 0 ? $0.minY < top : $0.minY > top } ?? false }
    }

    // MARK: what this Mac can show

    func only(_ canShow: (BarWidget) -> Bool) -> Bar { Bar(widgets: widgets.filter(canShow)) }
    /// This one in the order of `shown`. What was out of sight stays after the same neighbour, for the day it is back.
    func arranged(_ shown: Bar, hidden: (BarWidget) -> Bool) -> Bar {
        var new = shown.widgets
        for (rank, widget) in widgets.enumerated() where hidden(widget) {
            let before = widgets[..<rank].last { new.contains($0) }.flatMap(new.firstIndex)
            new.insert(widget, at: before.map { $0 + 1 } ?? 0)
        }
        return Bar(widgets: new)
    }

    // MARK: between two launches

    static let key = "bar"
    /// Skips what this version does not know. The first one when nothing in it makes sense. An empty one was a choice.
    static func load(from defaults: UserDefaults) -> Bar {
        guard let saved = defaults.stringArray(forKey: key) else { return .standard }
        let bar = saved.compactMap(BarWidget.init).reduce(Bar(widgets: [])) { $0.adding($1) }
        return bar.widgets.isEmpty && !saved.isEmpty ? .standard : bar
    }
    func save(in defaults: UserDefaults) { defaults.set(self == .standard ? nil : widgets.map(\.rawValue), forKey: Self.key) }
}
