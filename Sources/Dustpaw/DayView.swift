import SwiftUI

/// What came one day, by name. What took the most is on the left.
struct DayView: View {
    let day: Block
    private static let line = 44.0, head = 64.0, foot = 38.0, gap = 10.0

    var body: some View {
        GeometryReader { geo in
            let height = Double(geo.size.height) - 22, others = Array(day.parts.dropFirst())
            ScrollView {
                HStack(alignment: .top, spacing: Self.gap) {
                    Came(part: day.parts[0], most: lines(in: height))
                    if !others.isEmpty { VStack(spacing: Self.gap) { ForEach(others) { Came(part: $0, most: lines(in: (height + Self.gap) / Double(others.count) - Self.gap)) } } }
                }
                .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 18)
            }
        }
    }
    /// As many as there is room for, and never less than two: the page then scrolls.
    private func lines(in height: Double) -> Int { max(2, Int((height - Self.head - Self.foot) / Self.line)) }

    /// One type of things, with the biggest ones.
    private struct Came: View {
        let part: Block
        let most: Int
        @Environment(Model.self) private var model
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shown = part.lines.prefix(part.count == most + 1 ? most + 1 : most)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    if let icon = part.icon { IconView(icon).foregroundStyle(Theme.accent).frame(width: 32, height: 32).background(Theme.selection, in: .rect(cornerRadius: 9)) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(part.name).font(.system(size: 15, weight: .semibold))
                        Text(part.line).font(.system(size: 12.5)).foregroundStyle(Theme.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(brief(part.bytes)).font(.system(size: 19, weight: .semibold)).tracking(-0.3).monospacedDigit().fixedSize()
                }
                .padding(.horizontal, 12).frame(height: DayView.head).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                ForEach(shown) { line in LineView(line: line, isApp: part.id == FileBlocks.apps) { open(line) }.frame(height: DayView.line) }
                if part.count > shown.count {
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
                .padding(.horizontal, 8).frame(maxHeight: .infinity).background(isHovered ? .white : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
            }
            .buttonStyle(.plain).padding(.horizontal, 4).onHover { isHovered = $0 }
        }
    }
}
