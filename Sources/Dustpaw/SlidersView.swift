import SwiftUI

/// One setting of Optimize: on the line when it is fine.
struct Setting: Identifiable, Equatable {
    enum Mark { case waiting, now, fine, fix, aside }
    let id: String
    let name: String
    let text: String
    let mark: Mark
    /// A repair goes through the fine ones too: they stay on the line.
    let isOn: Bool

    /// All of them in Mole's order. A repair starts from what the check found.
    static func all(_ run: Run?, _ report: Report?, isRunning: Bool) -> [Setting] {
        let checked = run?.isPreview == true ? nil : report
        return Report.order.map { title, task in
            var mark = checked == nil ? Mark.waiting : .aside, isOn = false
            if let checked, let block = checked.blocks.first(where: { $0.rows.contains { $0.name == task.name } }) { mark = Self.mark(block.kind, isPreview: checked.isPreview) }
            isOn = mark == .fine
            if let run, let section = run.sections.last(where: { $0.title == title }) {
                mark = isRunning && section.id == run.sections.last?.id ? .now : Self.mark(Report.outcome(section, isPreview: run.isPreview), isPreview: run.isPreview)
                if mark != .now { isOn = mark == .fine }
            }
            return Setting(id: title, name: task.name, text: task.text, mark: mark, isOn: isOn)
        }
    }
    private static func mark(_ kind: Report.Kind, isPreview: Bool) -> Mark {
        switch kind {
        case .fine, .improved: .fine
        case .improvement: isPreview ? .fix : .fine
        case .onDemand: isPreview ? .aside : .fine
        default: .aside
        }
    }

    /// Where each one waits, from -1 at the top to 1 at the bottom. Never near the line: that is where the fine ones go.
    static let places = [-0.6, 0.55, -0.4, 0.45, -0.75, 0.7, -0.4, 0.5, -0.6, 0.4, 0.75, -0.45, 0.45, -0.7, 0.4, 0.65, -0.5, 0.55, -0.4]
}

/// The settings, one slider each, between the cat and what it says.
struct SlidersView: View {
    let stage: Stage
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let foot = 40.0

    var body: some View {
        let sliders = Setting.all(model.current, model.report, isRunning: model.isRunning || model.failure != nil), now = sliders.firstIndex { $0.mark == .now }
        let deck = stage.deck, step = stage.step, track = Double(deck.height) - 28 - Self.foot
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(sliders.enumerated()), id: \.element.id) { n, slider in
                VStack(spacing: 0) {
                    Capsule().fill(slider.mark == .now ? Theme.selection : Theme.line).frame(width: 4, height: track)
                        .overlay { knob(slider.mark).offset(y: slider.isOn ? 0 : Setting.places[n % Setting.places.count] * (track / 2 - 4)) }
                    IconView(Icon.of(slider.name)).foregroundStyle(ink(slider.mark)).frame(height: Self.foot, alignment: .bottom)
                }
                .frame(width: step).contentShape(.rect).help("\(slider.name). \(slider.text)")
            }
        }
        .background(alignment: .top) { Line().stroke(Theme.edge, style: StrokeStyle(lineWidth: 1, dash: [3, 4])).frame(height: 1).offset(y: track / 2 - 0.5) }
        // It goes from one setting to the next.
        .background(alignment: .leading) { if let now { RoundedRectangle(cornerRadius: 10).fill(Theme.chosen).padding(.vertical, -8).frame(width: step).offset(x: Double(now) * step).transition(.opacity) } }
        .padding(.top, 16).frame(width: deck.width, height: deck.height, alignment: .top)
        .background(Theme.backdrop, in: .rect(cornerRadius: 16))
        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0), value: sliders)
        // The words say it, and the report lists them all.
        .accessibilityHidden(true)
    }

    /// Flat, with no edge or shadow: nothing to drag here.
    private func knob(_ mark: Setting.Mark) -> some View {
        let color = switch mark {
        case .waiting: Color(light: 0xAEB8C2, dark: 0x666D76)
        case .now: model.failure == nil ? Theme.bright : Mood.Level.critical.fill
        case .fix: Theme.bright
        case .fine: Theme.neutral
        case .aside: Theme.idle
        }
        return Capsule().fill(color).frame(width: 18, height: 8)
    }
    private func ink(_ mark: Setting.Mark) -> Color {
        switch mark { case .now, .fix: Theme.accent; case .aside: Theme.edge; default: Theme.secondary }
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path { Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) } }
}
