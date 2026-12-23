import SwiftUI

/// The cat, what it has to say, and what to do next on this page.
struct HeroView: View {
    let height: CGFloat
    /// Not enough room for two buttons side by side.
    let isNarrow: Bool
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState
    @State private var isConfirming = false

    var body: some View {
        let mood = model.mood
        HStack(spacing: 14) {
            CatView(act: mood.act, framesPerSecond: mood.act == .asleep || model.page.isList ? 10 : activeState == .inactive && !model.isRunning ? 12 : 30)
                .frame(width: height * 1.05, height: height - 8)
                .background(alignment: .bottom) {
                    // Contact shadow: puts the cat on the ground.
                    Ellipse().fill(EllipticalGradient(colors: [Theme.text.opacity(0.2), .clear])).frame(width: height * 0.7, height: height * 0.1).offset(y: height * -0.055)
                        // The three dots and the "!" float.
                        .opacity(mood.act == .busy || mood.act == .failed ? 0 : 1)
                }
                .background { DotHalo().frame(width: height * 1.55, height: height * 1.3) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(mood.title)
                    .font(.system(size: isNarrow ? 26 : 30, weight: .semibold)).tracking(-0.6).lineLimit(2).minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
                if !mood.detail.isEmpty { Text(mood.detail).font(.system(size: 14)).foregroundStyle(Theme.secondary).lineLimit(2) }
            }
            // Not the detail: it follows Mole's steps and would blur into the next one.
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: mood.title)
            Spacer(minLength: 0)
            (isNarrow && model.page != .overview ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))) { buttons }.fixedSize()
            if model.page == .overview, let snapshot = model.snapshot { ScoreRing(score: snapshot.healthScore, level: snapshot.healthLevel).padding(.leading, 8) }
        }
        .padding(.leading, 12).padding(.trailing, 24).padding(.top, 8)
        .frame(height: height)
        .confirmationDialog(confirmTitle, isPresented: $isConfirming) {
            Button(model.page == .optimize ? "Apply" : "Delete", role: model.page == .optimize ? nil : .destructive) { model.apply() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.page == .optimize
                 ? "Fixes that need an admin password are skipped."
                 : "\(effects)These files are deleted for good. They don’t go to the Trash.")
        }
    }

    // MARK: what to do next

    @ViewBuilder private var buttons: some View {
        if let action = model.page.action {
            if model.isRunning, let run = model.current {
                Button(run.isPreview ? "Cancel" : "Stop Mole") { model.cancel() }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
            } else if model.current == nil, let report = model.report, report.id == model.pending(action)?.id {
                Button("Decide later") { model.go(.overview) }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
                Button(applyLabel(report)) { isConfirming = true }.buttonStyle(ActionButtonStyle(kind: .primary))
                    .disabled(model.isRunning || (action == .clean && model.selection.isEmpty))
            } else {
                let isFirst = model.report == nil && model.current == nil
                Button(action == .clean ? (isFirst ? "Scan caches" : "Scan again") : (isFirst ? "Check system" : "Check again")) { model.preview(action) }
                    .buttonStyle(ActionButtonStyle(kind: .primary)).disabled(model.isRunning)
            }
        } else if model.isEditing {
            Button("Done") { model.stepBack() }.buttonStyle(ActionButtonStyle(kind: .primary)).keyboardShortcut(.cancelAction)
        } else if model.page == .overview {
            if model.snapshot != nil {
                Button { model.toggleEditing() } label: { IconView(.layoutDashboard) }.buttonStyle(ActionButtonStyle()).help("Edit widgets (⌘E)").accessibilityLabel("Edit widgets")
            }
            if model.isRunning, let run = model.run {
                Button("See progress") { model.go(run.action.page) }.buttonStyle(ActionButtonStyle())
            } else if model.failure == nil, let report = model.unread {
                Button("See the report") { model.go(report.action.page) }.buttonStyle(ActionButtonStyle(kind: .primary))
            } else {
                Button("Run a checkup") { model.checkup() }.buttonStyle(ActionButtonStyle(kind: .primary))
            }
        }
    }

    private func applyLabel(_ report: Report) -> String {
        report.action == .clean ? (model.selection.isEmpty ? "Nothing checked" : "Free \(amount(report))…") : report.count == 1 ? "Apply…" : "Apply all…"
    }
    private var confirmTitle: String {
        guard let report = model.report else { return "" }
        return report.action == .optimize ? "Apply the improvements?" : "Delete \(amount(report))?"
    }
    private var effects: String {
        guard let rows = model.report?.block(.notice)?.rows, !rows.isEmpty else { return "" }
        return (model.selection.contains(.notice) ? "Has a side effect: " : "You keep: ")
            + rows.map { $0.name.prefix(1).lowercased() + $0.name.dropFirst() }.joined(separator: ", ") + ".\n\n"
    }
    /// Mole's own total when everything goes, else the sum of what is ticked.
    private func amount(_ report: Report) -> String {
        let ticked = report.choices.filter { model.selection.contains($0.kind) }
        return ticked.count == report.choices.count ? report.total ?? "these caches" : bytes(ticked.reduce(0) { $0 + $1.bytes })
    }
}

private struct ScoreRing: View {
    let score: Int
    let level: Mood.Level
    var body: some View {
        ZStack {
            Circle().stroke(Theme.track, lineWidth: 9)
            Circle().trim(from: 0, to: Double(min(100, max(0, score))) / 100)
                .stroke(level.fill, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: -1) {
                Text("\(score)").font(.system(size: 26, weight: .semibold)).monospacedDigit().contentTransition(.numericText(value: Double(score)))
                Text("out of 100").font(Theme.axis).foregroundStyle(Theme.secondary)
            }
        }
        .frame(width: 88, height: 88)
        .help("Health score")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mole health score").accessibilityValue("\(score) out of 100")
    }
}
