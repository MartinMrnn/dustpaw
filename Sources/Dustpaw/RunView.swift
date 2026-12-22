import SwiftUI

/// Mole at work: one line per area, all of them visible.
struct RunView: View {
    let run: Run
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Once it failed, only the steps done are worth showing.
            if model.isRunning {
                HStack(spacing: 14) {
                    // The number of areas comes from the last run: the bar only fills up once Mole is done.
                    let expected = max(run.expectedSections, run.sections.count), done = max(0, run.sections.count - 1)
                    HStack(spacing: 3) {
                        ForEach(0..<expected, id: \.self) { i in
                            Capsule().fill(i < done ? Theme.accent : i == done ? Theme.accent.opacity(0.4) : Theme.track)
                        }
                    }
                    .frame(height: 6)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Progress").accessibilityValue("Step \(run.sections.count) of \(expected)")
                    Text(run.started, style: .timer).font(Theme.figure).foregroundStyle(Theme.secondary).fixedSize().accessibilityLabel("Elapsed time")
                }
                .frame(height: 20)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 32), count: run.action == .clean ? 1 : 2), spacing: 0) {
                ForEach(run.sections) { section in
                    let isLast = section.id == run.sections.count - 1
                    SectionRow(section: section, isCurrent: model.isRunning && isLast, isFailed: !model.isRunning && isLast,
                               largest: run.action == .clean ? run.sections.map(\.bytes).max() ?? 0 : nil)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: run.sections.count)
            if run.action == .clean, run.isPreview, model.isRunning {
                Text("This takes 1 to 4 minutes. The report then sorts everything by risk.").font(Theme.caption).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct SectionRow: View {
    let section: Run.Section
    let isCurrent: Bool
    /// Mole stopped here.
    let isFailed: Bool
    /// Scale of the bars, nil when sizes mean nothing.
    let largest: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if isCurrent { ProgressView().controlSize(.mini) } else { IconView(isFailed ? .circleXSolid : .check).foregroundStyle((isFailed ? Mood.Level.critical : .good).fill) }
            }
            .frame(width: 16)
            .accessibilityLabel(isCurrent ? "In progress" : isFailed ? "Stopped here" : "Done")
            Text(label(section: section.title)).font(isCurrent ? Theme.label : Theme.body).lineLimit(1).frame(width: 200, alignment: .leading)
            if let largest {
                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: 4).fill(Theme.accent).frame(width: section.bytes > 0 ? max(3, geo.size.width * section.bytes / largest) : 0)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: section.bytes / largest)
                }
                .frame(height: 12)
                .accessibilityHidden(true)
                Text(section.bytes >= 1e6 ? "≈ \(bytes(section.bytes))" : "").font(Theme.figure).frame(width: 84, alignment: .trailing)
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(height: 28)
        .accessibilityElement(children: .combine)
    }
}
