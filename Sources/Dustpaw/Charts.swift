import SwiftUI

/// The last two minutes, one point every two seconds. Hover to read a past value.
struct Trend: View {
    struct Series { let color: Color; let values: [Double]; var name = "" }
    let series: [Series]
    let ceiling: Double
    /// A small card has no room for the words under the graph.
    var isWide = true
    let format: (Double) -> String
    @Environment(Model.self) private var model
    @State private var hoverX: CGFloat?

    private var now: String { model.isPaused ? "when paused" : "now" }
    private var count: Int { series[0].values.count }
    /// Widens as points come in, so the first ones already fill the card.
    private var capacity: Int { min(60, max(15, count)) }

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geo in
                let step = geo.size.width / CGFloat(capacity - 1)
                let x = { (i: Int) in geo.size.width - CGFloat(count - 1 - i) * step }
                let y = { (v: Double) in 2 + (geo.size.height - 4) * (1 - min(ceiling, max(0, v)) / ceiling) }
                ForEach([0, 0.5, 1], id: \.self) { level in
                    Rectangle().fill(Theme.track).frame(height: 1).position(x: geo.size.width / 2, y: y(ceiling * level))
                }
                ForEach(series.indices, id: \.self) { s in
                    let points = series[s].values.enumerated().map { CGPoint(x: x($0.offset), y: y($0.element)) }
                    if let first = points.first, let last = points.last {
                        Path { path in
                            path.move(to: CGPoint(x: first.x, y: geo.size.height - 2))
                            points.forEach { path.addLine(to: $0) }
                            path.addLine(to: CGPoint(x: last.x, y: geo.size.height - 2))
                        }
                        .fill(LinearGradient(colors: [series[s].color.opacity(0.28), series[s].color.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                        Path { $0.addLines(points) }
                            .stroke(series[s].color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        Circle().fill(series[s].color).stroke(Theme.raised, lineWidth: 2).frame(width: 8, height: 8).position(last)
                    }
                }
                if let hoverX, count > 0 {
                    let i = min(count - 1, max(0, count - 1 - Int(((geo.size.width - hoverX) / step).rounded())))
                    Rectangle().fill(Theme.secondary).frame(width: 1, height: geo.size.height).position(x: x(i), y: geo.size.height / 2)
                    (isWide ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 1))) {
                        ForEach(series.indices, id: \.self) { s in
                            HStack(spacing: 4) {
                                Circle().fill(series[s].color).frame(width: 6, height: 6)
                                Text(series[s].name + format(series[s].values[i])).foregroundStyle(Theme.text)
                            }
                        }
                        Text(i == count - 1 ? now : "\((count - 1 - i) * 2) s ago").foregroundStyle(Theme.secondary)
                    }
                    .font(Theme.caption).monospacedDigit().fixedSize()
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .bubble()
                    .position(x: isWide ? min(max(x(i), 90), geo.size.width - 90) : geo.size.width / 2, y: -10)
                }
            }
            if isWide {
                HStack {
                    Text(capacity == 60 ? "2 min ago" : "\(capacity * 2) s ago")
                    Spacer()
                    Text(now)
                }
                .font(Theme.axis).foregroundStyle(Theme.secondary)
            }
        }
        .contentShape(.rect)
        .onContinuousHover { phase in if case .active(let p) = phase { hoverX = p.x } else { hoverX = nil } }
    }
}

private extension View {
    /// Behind what a drawing says under the pointer.
    func bubble() -> some View {
        background(Theme.raised, in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line) }
            .shadow(color: .black.opacity(0.10), radius: 6, y: 2)
    }
}

private func percent(_ part: Double, of whole: Double) -> String {
    let share = part / max(1, whole) * 100
    return share < 1 ? "less than 1%" : "\(Int(share.rounded()))%"
}

/// Parts of a whole, with a gap between them.
struct PartsBar: View {
    /// The track takes what is left of `total`.
    let parts: [(value: Double, color: Color)]
    let total: Double
    var height: CGFloat = 14
    var track = Theme.track
    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                let isFull = parts.reduce(0) { $0 + $1.value } >= total
                ForEach(parts.indices, id: \.self) { i in
                    parts[i].color.frame(width: isFull && i == parts.count - 1 ? nil : max(3, geo.size.width * parts[i].value / max(1, total) - 2))
                }
                if !isFull { track }
            }
        }
        .frame(height: height)
        .clipShape(.rect(cornerRadius: height / 3))
    }
}

struct Legend: View {
    let color: Color
    let name: String
    let value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                Text(value).font(Theme.caption.weight(.medium)).monospacedDigit()
            }
        }
        .fixedSize()
    }
}

/// The whole disk: each tile takes its true share of it, free space included. Point at one to read more.
struct DiskTiles: View {
    /// None until the disk is weighed.
    let parts: [Storage.Part]?
    let used: Double, free: Double
    let isWide: Bool
    /// Why a part of Other has no size.
    let unread: String
    /// Reads the home folder. None once it was asked for.
    var read: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pointed: String?

    struct Tile: Identifiable { let part: Storage.Part; let frame: CGRect; var id: String { part.name } }
    private static let gap = 2.0

    var body: some View {
        GeometryReader { geo in
            // Too thin to say it itself.
            let isFull = !isWide && free / (used + free) * geo.size.height < 16
            let size = CGSize(width: geo.size.width, height: geo.size.height - (isFull ? 16 : 0))
            let tiles = Self.layout(parts ?? [.init(name: "Used", bytes: Int(used))], used: used, free: free, in: size, isWide: isWide)
            let shown = tiles.first { $0.id == pointed }
            ZStack(alignment: .topLeading) {
                ForEach(Array(tiles.enumerated()), id: \.element.id) { i, tile in
                    drawn(tile, order: i, in: geo.size).opacity(shown == nil || shown?.id == tile.id ? 1 : 0.5)
                }
                if isFull { Text("\(bytes(free)) free").font(.system(size: 11, weight: .medium)).monospacedDigit().offset(y: size.height + 3).accessibilityHidden(true) }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.8), value: parts)
            .contentShape(.rect)
            // Around a thin tile too, or nobody could point at it.
            .onContinuousHover { phase in
                guard case .active(let point) = phase else { return pointed = nil }
                pointed = tiles.filter { $0.frame.insetBy(dx: -3, dy: -3).contains(point) }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }?.id
            }
            .overlay {
                if let tile = shown {
                    // Away from the tile it is about, and never over the button, at the top left of its tile.
                    let asks = read != nil && tile.id == "Other"
                    let side: Alignment = isWide ? (asks || tile.frame.midX < size.width / 2 ? .topTrailing : .topLeading) : asks || tile.frame.midY < size.height / 2 ? .bottom : .top
                    detail(tile.part, width: min(168, size.width)).id(tile.id).transition(.opacity).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: pointed)
        }
    }

    private func drawn(_ tile: Tile, order: Int, in size: CGSize) -> some View {
        // On whole pixels: the bytes change every 2 seconds, and a move nobody can see would still be animated.
        let pixel = { (at: CGFloat) in (at * 2).rounded() / 2 }, x = pixel(tile.frame.minX), y = pixel(tile.frame.minY)
        let width = max(2, pixel(tile.frame.maxX) - x - Self.gap), height = max(2, pixel(tile.frame.maxY) - y - Self.gap)
        let center = CGPoint(x: x + width / 2, y: y + height / 2), anchor = UnitPoint(x: center.x / max(1, size.width), y: center.y / max(1, size.height))
        let arrival = Animation.spring(response: 0.45, dampingFraction: 0.7).delay(Double(order) * 0.07)
        return said(tile.part, width: width, height: height)
            .position(center)
            // One after the other, the biggest first.
            .transition(reduceMotion ? .identity : .scale(scale: 0.4, anchor: anchor).combined(with: .opacity).animation(arrival))
    }

    /// With what VoiceOver says: the same as the bubble.
    @ViewBuilder private func said(_ part: Storage.Part, width: Double, height: Double) -> some View {
        let label = TileLabel(part: part, width: width, height: height, asks: read != nil)
        let value = ([amount(part)] + lines(part).map { "\($0.name) \($0.value)" }).joined(separator: ", ")
        if let read, part.name == "Other" {
            Button(action: read) { label }.buttonStyle(.plain).accessibilityLabel(part.name).accessibilityValue(value).accessibilityHint("See your files")
        } else {
            label.accessibilityElement(children: .ignore).accessibilityLabel(part.name).accessibilityValue(value)
        }
    }

    private func detail(_ part: Storage.Part, width: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) { TileIcon(name: part.name, size: 16); Text(part.name).font(Theme.caption.weight(.semibold)) }
            Text(amount(part)).font(.system(size: 11)).monospacedDigit()
            VStack(alignment: .leading, spacing: 1) {
                ForEach(lines(part), id: \.name) { line in
                    HStack(spacing: 0) { Text(line.name).fixedSize(horizontal: false, vertical: true); if !line.value.isEmpty { Spacer(minLength: 4); Text(line.value).monospacedDigit().fixedSize() } }
                }
            }
            .font(Theme.axis).foregroundStyle(Theme.secondary)
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(width: width, alignment: .leading)
        .bubble()
    }

    private func amount(_ part: Storage.Part) -> String {
        "\(bytes(Double(part.bytes))), \(percent(Double(part.bytes), of: used + free)) of the disk"
    }

    private func lines(_ part: Storage.Part) -> [(name: String, value: String)] {
        if part.holds.isEmpty { return Self.about[part.name].map { [($0, "")] } ?? [] }
        return part.holds.map { ($0.name, $0.bytes > 0 ? bytes(Double($0.bytes)) : unread) }
    }

    private static let about = [
        "Photos": "Your photo library and your pictures.", "Videos": "Your films and videos.", "Music": "Your songs and sounds.",
        "Documents": "Your documents and most of your other files.", "Apps": "All your apps, Apple’s included.", "macOS": "The system of your Mac.",
        "App data": "What your apps save for themselves.", "Caches": "Copies your apps keep to go faster.", "Developer": "Hidden files, and tools to make apps.",
        "Other": "Everything else on your disk.", "Free": "Room for new files.", "Used": "Being sorted by category.",
    ]

    /// Free space is cut off one end, then Other. The rest makes lines of tiles, wider than tall: names need width.
    static func layout(_ parts: [Storage.Part], used: Double, free: Double, in size: CGSize, isWide: Bool) -> [Tile] {
        // The gap after the last tile falls outside.
        var area = CGRect(x: 0, y: 0, width: size.width + gap, height: size.height + gap)
        func cut(_ share: Double, isColumn: Bool) -> CGRect {
            let (end, rest) = area.divided(atDistance: share * (isColumn ? area.width : area.height), from: isColumn ? .maxXEdge : .maxYEdge)
            area = rest
            return end
        }
        var ends = [Tile(part: .init(name: "Free", bytes: Int(free)), frame: cut(free / max(1, used + free), isColumn: isWide))], named = parts
        if named.last?.name == "Other", let other = named.popLast() {
            let share = Double(other.bytes) / Double(parts.reduce(0) { $0 + $1.bytes })
            // A small card only has a column for it when its name fits.
            ends.insert(Tile(part: other, frame: cut(share, isColumn: isWide || share * area.width > 62)), at: 0)
        }
        let frames = squares(named.map { Double($0.bytes) }[...], in: area.applying(.init(scaleX: 1 / 3, y: 1))).map { $0.applying(.init(scaleX: 3, y: 1)) }
        return zip(named, frames).map { Tile(part: $0, frame: $1) } + ends
    }

    /// Fills `area` line after line, each tile as close to a square as it gets.
    private static func squares(_ sizes: ArraySlice<Double>, in area: CGRect) -> [CGRect] {
        guard !sizes.isEmpty, area.width > 0, area.height > 0 else { return sizes.map { _ in .zero } }
        let isWide = area.width >= area.height, side = min(area.width, area.height), scale = area.width * area.height / sizes.reduce(0, +)
        func depth(_ n: Int) -> Double { sizes.prefix(n).reduce(0, +) * scale / side }
        func worst(_ n: Int) -> Double { sizes.prefix(n).map { let long = $0 * scale / depth(n); return max(long / depth(n), depth(n) / long) }.max()! }
        let n = (1...sizes.count).first { $0 == sizes.count || worst($0 + 1) > worst($0) }!
        var (line, rest) = area.divided(atDistance: depth(n), from: isWide ? .minXEdge : .minYEdge)
        let tiles = sizes.prefix(n).map { size in
            let (tile, left) = line.divided(atDistance: size * scale / depth(n), from: isWide ? .minYEdge : .minXEdge)
            line = left
            return tile
        }
        return tiles + squares(sizes.dropFirst(n), in: rest)
    }
}

/// What a tile has room for: its icon, its name and its size, then less and less.
private struct TileLabel: View {
    let part: Storage.Part
    let width: Double, height: Double
    /// Other only: a click reads what is missing.
    let asks: Bool

    var body: some View {
        let isKnown = part.name != "Free" && part.name != "Used"
        let name = Text(part.name).font(.system(size: 11, weight: .medium)), size = Text(bytes(Double(part.bytes))).font(.system(size: 11)).monospacedDigit()
        let words = VStack(alignment: .leading, spacing: 0) { name; size }
        ViewThatFits {
            if asks, part.name == "Other" {
                let button = Text("See your files").font(Theme.caption.weight(.medium)).foregroundStyle(Theme.accent).padding(.horizontal, 8).padding(.vertical, 4).background(Theme.raised, in: .rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 8) { HStack(spacing: 6) { TileIcon(name: part.name, size: 24); words }; button }.padding(8)
                VStack(alignment: .leading, spacing: 4) { HStack(spacing: 4) { name; size }; button }.padding(6)
                button.padding(2)
            }
            if isKnown {
                if let some = holds {
                    VStack(alignment: .leading, spacing: 4) {
                        TileIcon(name: part.name, size: 20)
                        words
                        Text(some).font(Theme.axis).lineLimit(4).frame(width: max(52, width - 14), alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(7)
                }
                HStack(spacing: 6) { TileIcon(name: part.name, size: 24); words }.padding(6)
                HStack(spacing: 5) { TileIcon(name: part.name, size: 16); name; size }.padding(.horizontal, 6).padding(.vertical, 2)
            }
            words.padding(.horizontal, isKnown ? 4 : 7).padding(.vertical, 6)
            HStack(spacing: 4) { name; size }.padding(.horizontal, 5)
            if width > 48 {
                VStack(alignment: .leading, spacing: -1) { name; size }.minimumScaleFactor(0.75).frame(width: width - 6, height: 25, alignment: .leading).padding(.horizontal, 3)
                if height > 9 { name.minimumScaleFactor(0.75).frame(width: width - 6, height: min(12, height), alignment: .leading).padding(.horizontal, 3) }
            }
            name.padding(.horizontal, 2)
            if isKnown { TileIcon(name: part.name, size: 14).padding(2) }
            Color.clear.frame(width: 0, height: 0)
        }
        .lineLimit(1)
        .frame(width: width, height: height, alignment: height > 60 || !isKnown ? .topLeading : .leading)
        .foregroundStyle(isKnown ? .white : Theme.text)
        .background(fill, in: .rect(cornerRadius: min(5, min(width, height) / 3)))
        .overlay { if part.name == "Used" { ProgressView().controlSize(.small) } }
    }

    private var holds: String? {
        let names = part.holds.map(\.name).filter { $0 != "Everything else" }
        return names.isEmpty ? nil : names.prefix(2).joined(separator: ", ") + " and more"
    }
    private var fill: Color {
        switch part.name {
        case "Free": Theme.track
        case "Used": Theme.edge
        case "Other": Theme.neutral
        default: Theme.solid
        }
    }
}

/// The app people open for it, or an icon of ours.
private struct TileIcon: View {
    let name: String
    let size: Double
    private static let apps = ["Photos": "/System/Applications/Photos.app", "Videos": "/System/Applications/TV.app", "Music": "/System/Applications/Music.app", "Apps": "/System/Applications/App Store.app", "macOS": "/System/Library/CoreServices/Finder.app"]
    private static let icons: [String: Icon] = ["App data": .database, "Caches": .brushCard, "Developer": .terminal, "Other": .layers]
    var body: some View {
        if let app = Self.apps[name] { AppIcon(path: app, size: size) }
        else if name == "Documents" { Image(nsImage: NSWorkspace.shared.icon(for: .folder)).resizable().frame(width: size, height: size).accessibilityHidden(true) }
        else if let icon = Self.icons[name] { IconView(icon).frame(width: size, height: size) }
    }
}

/// How busy each core is.
struct CoreBars: View {
    let cores: [Double]
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(cores.indices, id: \.self) { i in
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.track)
                    RoundedRectangle(cornerRadius: 2).fill(Theme.solid).frame(height: max(2, 28 * min(100, max(0, cores[i])) / 100))
                }
                .frame(width: 7, height: 28)
                .help("Core \(i + 1): \(Int(cores[i].rounded()))%")
            }
        }
    }
}

/// The apps that take the most memory, each standing on its column. When one overtakes another, they swap places.
struct AppColumns: View {
    let apps: [Sensors.App]
    /// The memory of this Mac.
    let total: Double
    let isWide: Bool
    @Binding var pointed: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let top = apps.first?.bytes ?? 1, icon = isWide ? 28.0 : 22.0, isPointed = apps.contains { $0.name == pointed }
        HStack(spacing: 0) {
            ForEach(apps, id: \.name) { app in
                VStack(spacing: 4) {
                    GeometryReader { geo in
                        VStack(spacing: 4) {
                            AppMark(app: app, size: icon)
                            RoundedRectangle(cornerRadius: 4).fill(Theme.solid).frame(maxWidth: 36).frame(height: max(3, ((geo.size.height - icon - 4) * app.bytes / top).rounded()))
                        }
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                    }
                    // The same unit for all, so that they compare.
                    if isWide { Text("\(decimal(app.bytes / 1_073_741_824)) GB").font(Theme.axis).foregroundStyle(Theme.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7) }
                }
                // No gap between two columns, or the bubble would blink.
                .padding(.horizontal, 2).contentShape(.rect)
                .opacity(!isPointed || pointed == app.name ? 1 : 0.5)
                .onHover { isInside in if isInside { pointed = app.name } else if pointed == app.name { pointed = nil } }
                .accessibilityElement(children: .ignore).accessibilityLabel(app.name).accessibilityValue(AppDetail.amount(app, total))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.8), value: apps)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: pointed)
    }
}

/// The app under the pointer, and its share of the memory.
struct AppDetail: View {
    let app: Sensors.App
    let total: Double
    static func amount(_ app: Sensors.App, _ total: Double) -> String { "\(bytes(app.bytes, .memory)), \(percent(app.bytes, of: total)) of \(bytes(total, .memory))" }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) { AppMark(app: app, size: 16); Text(app.name).font(Theme.caption.weight(.semibold)).truncationMode(.middle) }
            Text(Self.amount(app, total)).font(.system(size: 11)).monospacedDigit().minimumScaleFactor(0.8)
        }
        .lineLimit(1).foregroundStyle(Theme.text)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: 142, alignment: .leading)
        .bubble()
    }
}

/// The icon of an app. A program without one has the one of the Terminal.
struct AppMark: View {
    let app: Sensors.App
    let size: Double
    var body: some View {
        if let path = app.path { AppIcon(path: path, size: size) } else {
            IconView(.terminal, size: size < 20 ? 12 : nil).foregroundStyle(Theme.secondary).frame(width: size - 4, height: size - 4).background(Theme.track, in: .rect(cornerRadius: min(6, size / 4))).padding(2)
        }
    }
}

/// One bar for each time, the last one on the right.
struct Bars: View {
    let bars: [(label: String, value: Double)]
    var body: some View {
        let top = bars.map(\.value).max() ?? 1
        HStack(spacing: 10) {
            ForEach(bars.indices, id: \.self) { i in
                VStack(spacing: 4) {
                    GeometryReader { geo in
                        let height = max(3, geo.size.height * bars[i].value / top)
                        RoundedRectangle(cornerRadius: 4).fill(Theme.solid).frame(height: height).offset(y: geo.size.height - height)
                    }
                    Text(bars[i].label).font(Theme.axis).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                .frame(maxWidth: 48)
            }
        }
    }
}
