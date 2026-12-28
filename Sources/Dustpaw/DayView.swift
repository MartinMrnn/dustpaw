import SwiftUI

/// What came one day, by name. What took the most comes first.
struct DayView: View {
    let day: Block
    @Environment(AIModel.self) private var ai
    private static let line = 44.0, head = 64.0, foot = 38.0, gap = 10.0

    var body: some View {
        GeometryReader { geo in
            let columns = columns(in: Double(geo.size.height) - 22)
            ScrollView {
                HStack(alignment: .top, spacing: Self.gap) {
                    ForEach(columns.indices, id: \.self) { column in
                        VStack(spacing: Self.gap) { ForEach(columns[column], id: \.part.id) { Came(part: $0.part, shown: $0.shown) } }
                    }
                }
                .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 18)
            }
        }
    }
    /// What AI and dev brought that day is known last.
    private static let coming = { var one = Block(id: "coming", name: "AI and dev", icon: .toolbox, line: "Still being read.", things: []); one.isComing = true; return one }()
    /// The first has all the height it needs. Each of the others then goes where there is the most room.
    private func columns(in height: Double) -> [[(part: Block, shown: Int)]] {
        let first: [Block] = ai.date == nil ? [Self.coming] : [], others = first + Array(day.parts.dropFirst())
        /// As many as there is room for, and never less than two: the page then scrolls.
        func shown(_ part: Block, in height: Double) -> Int {
            let most = max(2, Int((height - Self.head - Self.foot) / Self.line))
            return min(part.lines.count, part.count == most + 1 ? most + 1 : most)
        }
        var columns = [[(part: day.parts[0], shown: shown(day.parts[0], in: height))]]
        guard !others.isEmpty else { return columns }
        columns.append([])
        func tall(_ column: Int) -> Double { columns[column].reduce(0) { $0 + Self.head + Self.gap + Double($1.shown) * Self.line + ($1.part.count > $1.shown ? Self.foot : 0) } }
        for part in others { columns[tall(1) <= tall(0) ? 1 : 0].append((part, shown(part, in: (height + Self.gap) / Double(others.count) - Self.gap))) }
        return columns
    }

    /// One type of things, with the biggest ones.
    private struct Came: View {
        let part: Block
        let shown: Int
        @Environment(Model.self) private var model
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    if let icon = part.icon { IconView(icon).foregroundStyle(Theme.accent).frame(width: 32, height: 32).background(Theme.selection, in: .rect(cornerRadius: 9)) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(part.name).font(.system(size: 15, weight: .semibold))
                        Text(part.line).font(.system(size: 12.5)).foregroundStyle(Theme.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    if part.isComing { Coming(width: 52, height: 15) } else { Text(brief(part.bytes)).font(.system(size: 19, weight: .semibold)).tracking(-0.3).monospacedDigit().fixedSize() }
                }
                .padding(.horizontal, 12).frame(height: DayView.head).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                ForEach(part.lines.prefix(shown)) { line in LineView(line: line, isApp: part.id == FileBlocks.apps) { open(line) }.frame(height: DayView.line) }
                if part.count > shown {
                    Button("Show all \(part.count.formatted(.number.locale(english)))") { open(nil) }.buttonStyle(.plain).font(Theme.label).foregroundStyle(Theme.accent).padding(.horizontal, 12).frame(height: DayView.foot)
                        .accessibilityLabel("Show all: \(part.name)")
                }
            }
            .padding(.bottom, 6).frame(maxWidth: .infinity, alignment: .leading).background(Theme.backdrop, in: .rect(cornerRadius: 13))
        }

        private func open(_ line: Block.Line?) {
            let way = line.flatMap { part.trail(to: $0.id) } ?? part.opened([])
            model.open(model.trail + [part.id] + way, sought: line?.id)
        }
    }

    private struct LineView: View {
        let line: Block.Line
        let isApp: Bool
        let open: () -> Void
        @State private var isHovered = false

        var body: some View {
            Button(action: open) {
                HStack(spacing: 10) {
                    if isApp { AppIcon(path: line.id, size: 28) }
                    VStack(alignment: .leading, spacing: 1) {
                        // Cut in the middle: the end of a file name says what it is.
                        Text(line.name).font(Theme.label).foregroundStyle(Theme.text).truncationMode(.middle)
                        Text([line.date.formatted(.dateTime.hour().minute().locale(english)), line.place].filter { !$0.isEmpty }.joined(separator: " · ")).truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(brief(line.bytes)).monospacedDigit().fixedSize()
                    Swatch(state: line.state)
                }
                .font(Theme.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                .padding(.horizontal, 8).frame(maxHeight: .infinity).background(isHovered ? Theme.chosen : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
            }
            .buttonStyle(.plain).padding(.horizontal, 4).onHover { isHovered = $0 }
        }
    }
}
