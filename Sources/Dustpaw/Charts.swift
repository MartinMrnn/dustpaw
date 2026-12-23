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
                        Circle().fill(series[s].color).stroke(.white, lineWidth: 2).frame(width: 8, height: 8).position(last)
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
                    .background(.white, in: .rect(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line) }
                    .shadow(color: .black.opacity(0.10), radius: 6, y: 2)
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

/// Parts of a whole, with a gap between them.
struct PartsBar: View {
    /// The track takes what is left of `total`.
    let parts: [(value: Double, color: Color)]
    let total: Double
    var height: CGFloat = 14
    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                let isFull = parts.reduce(0) { $0 + $1.value } >= total
                ForEach(parts.indices, id: \.self) { i in
                    parts[i].color.frame(width: isFull && i == parts.count - 1 ? nil : max(3, geo.size.width * parts[i].value / max(1, total) - 2))
                }
                if !isFull { Theme.track }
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

/// How busy each core is.
struct CoreBars: View {
    let cores: [Double]
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(cores.indices, id: \.self) { i in
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.track)
                    RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(height: max(2, 28 * min(100, max(0, cores[i])) / 100))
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
    let isWide: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let top = apps.first?.bytes ?? 1, icon = isWide ? 28.0 : 22.0
        HStack(spacing: 4) {
            ForEach(apps, id: \.name) { app in
                let size = bytes(app.bytes, .memory)
                VStack(spacing: 4) {
                    GeometryReader { geo in
                        VStack(spacing: 4) {
                            if let path = app.path { AppIcon(path: path, size: icon) } else {
                                IconView(.terminal).foregroundStyle(Theme.secondary).frame(width: icon - 4, height: icon - 4).background(Theme.track, in: .rect(cornerRadius: 6)).padding(2)
                            }
                            RoundedRectangle(cornerRadius: 4).fill(Theme.accent).frame(maxWidth: 36).frame(height: max(3, (geo.size.height - icon - 4) * app.bytes / top))
                        }
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                    }
                    // The same unit for all, so that they compare.
                    if isWide { Text("\(decimal(app.bytes / 1_073_741_824)) GB").font(Theme.axis).foregroundStyle(Theme.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7) }
                }
                .contentShape(.rect).help("\(app.name), \(size)")
                .accessibilityElement(children: .ignore).accessibilityLabel(app.name).accessibilityValue(size)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.8), value: apps)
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
                        RoundedRectangle(cornerRadius: 4).fill(Theme.accent).frame(height: height).offset(y: geo.size.height - height)
                    }
                    Text(bars[i].label).font(Theme.axis).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                .frame(maxWidth: 48)
            }
        }
    }
}
