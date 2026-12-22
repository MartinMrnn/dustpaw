import SwiftUI

/// Actions, then what was done before.
struct RailView: View {
    @Environment(Model.self) private var model
    @State private var isConfirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.snapshot?.hardware.model ?? "Your Mac").font(Theme.label)
                    Text(model.snapshot?.hardware.cpuModel ?? " ").font(Theme.caption).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button { model.togglePause() } label: {
                    Image(systemName: model.isPaused ? "play.fill" : "pause.fill").font(.system(size: 11)).frame(width: 32, height: 32).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.secondary)
                .padding(.trailing, -10)
                .help(model.isPaused ? "Resume monitoring (⌘P)" : "Pause monitoring (⌘P)")
                .accessibilityLabel(model.isPaused ? "Resume monitoring" : "Pause monitoring")
            }
            .padding(.bottom, 16)

            action(.clean, icon: "wind", title: "Clean", text: "Caches, logs and leftovers from deleted apps.", scan: "Scan caches")
            .padding(.bottom, 12)
            action(.optimize, icon: "slider.horizontal.3", title: "Optimize", text: "Small macOS fixes to keep it in shape.", scan: "Check system")
            .padding(.bottom, 24)

            Text("History").font(Theme.title).padding(.bottom, 4)
            if model.history.isEmpty {
                Text("Your scans and cleanups will show up here.")
                    .font(Theme.caption).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                // As many as the height allows, never a scroll.
                ViewThatFits(in: .vertical) {
                    ForEach([7, 6, 5, 4, 3, 2, 1], id: \.self) { n in
                        VStack(spacing: 0) { ForEach(model.history.prefix(n)) { HistoryRow(session: $0, report: model.report(for: $0)) } }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .padding(.top, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.rail)
        .confirmationDialog(confirmTitle, isPresented: $isConfirming) {
            Button(model.report?.action == .optimize ? "Apply" : "Delete", role: model.report?.action == .optimize ? nil : .destructive) { model.apply() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.report?.action == .optimize
                 ? "Mole applies the improvements in the report. Anything that needs an admin password is skipped."
                 : "\(effects)Deleted for good, without going through the Trash. The total may shift a little if apps changed since the scan.")
        }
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

    @ViewBuilder
    private func action(_ action: Action, icon: String, title: String, text: String, scan: String) -> some View {
        let shown = model.report?.action == action ? model.report : nil
        let pending = model.pending(action)
        Card { VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) { IconTile(icon: icon); Text(title).font(Theme.title) }
            Text(text).font(Theme.caption).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true).padding(.bottom, 4)
            if let run = model.run, run.action == action {
                Button(!model.isRunning ? "Back to dashboard" : run.isPreview ? "Cancel" : "Stop Mole") { model.cancel() }
                    .buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
            } else if let shown {
                if shown.id == pending?.id {
                    Button(applyLabel(shown)) { isConfirming = true }.buttonStyle(ActionButtonStyle(kind: .primary))
                        .disabled(action == .clean && model.selection.isEmpty)
                    Button("Decide later") { model.dismiss() }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
                    Text((shown.choices.count > 1 ? "Check what you want to clean in the report. " : "") + "It stays in your history.")
                        .font(Theme.caption).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    Button(action == .clean ? "Scan again" : "Check again") { model.preview(action) }.buttonStyle(ActionButtonStyle(kind: .tinted))
                    Button("Back to dashboard") { model.dismiss() }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
                }
            } else if let pending {
                Button("See the report") { model.open(pending) }
                    .buttonStyle(ActionButtonStyle(kind: action == .clean && model.report == nil ? .primary : .tinted)).disabled(model.isRunning)
            } else {
                Button(scan) { model.preview(action) }
                    .buttonStyle(ActionButtonStyle(kind: action == .clean && model.run == nil && model.report == nil ? .primary : .tinted)).disabled(model.isRunning)
            }
        } }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func applyLabel(_ report: Report) -> String {
        report.action == .clean ? (model.selection.isEmpty ? "Nothing checked" : "Free \(amount(report))…") : report.count == 1 ? "Apply…" : "Apply all…"
    }
}

/// One past run. A click opens its report, when Dustpaw made it.
private struct HistoryRow: View {
    let session: History.Session
    let report: Report?
    @Environment(Model.self) private var model
    @State private var isHovered = false

    private var isPartial: Bool { report?.block(.left) != nil }
    private var title: String {
        switch (session.action, session.isPreview) {
        case (.clean, true): "Caches scanned"
        case (.clean, false): isPartial ? "Partly cleaned" : "Caches cleaned"
        case (_, true): "System checked"
        case (_, false): "System tuned"
        }
    }
    private var figure: String {
        if session.action == .clean { return session.size.flatMap(Run.size) ?? "" }
        return session.items.map { $0 == 1 ? "1 fix" : "\($0) fixes" } ?? ""
    }

    var body: some View {
        Button { if let report { model.open(report) } } label: {
            HStack(spacing: 10) {
                Image(systemName: session.isPreview ? "magnifyingglass" : isPartial ? "exclamationmark.triangle.fill" : "checkmark").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(session.isPreview ? Theme.secondary : isPartial ? Mood.Level.warning.fill : Mood.Level.good.fill).frame(width: 14)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(Theme.body).lineLimit(1)
                    Text(session.ended.map(day) ?? "Interrupted").font(Theme.caption).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 4)
                Text(figure).font(Theme.caption.weight(.medium)).monospacedDigit().fixedSize().foregroundStyle(session.isPreview ? Theme.secondary : Mood.Level.good.ink)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.secondary).opacity(report == nil ? 0 : 1)
            }
            .padding(.horizontal, 8).frame(height: 42)
            .background(report != nil && (isHovered || report?.id == model.report?.id) ? Theme.track : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -8)
        .onHover { isHovered = $0 }
        .allowsHitTesting(report != nil && !model.isRunning)
        .help(report == nil ? "" : "See the report")
        .accessibilityElement(children: .combine)
    }
}
