import SwiftUI

/// What Mole did in the past month, newest first.
struct HistoryView: View {
    @Environment(Model.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("History").font(.system(size: 22, weight: .semibold)).padding(.horizontal, 24).accessibilityAddTraits(.isHeader)
            Text(model.sessions.isEmpty ? "Nothing in the past month" : "Your scans, cleanups and tune-ups of the past month")
                .font(Theme.body).foregroundStyle(Theme.secondary).padding(.horizontal, 24).padding(.top, 2).padding(.bottom, 14)
            ScrollView {
                // The rows add 10 pt of their own: the text lines up with the title, the hover sticks out.
                LazyVStack(spacing: 2) { ForEach(model.sessions) { HistoryRow(session: $0, report: model.report(for: $0)) } }.padding(.horizontal, 14)
            }
        }
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// One past run. A click opens its report, when Dustpaw made it.
private struct HistoryRow: View {
    let session: History.Session
    let report: Report?
    @Environment(Model.self) private var model
    @State private var isHovered = false

    private var isPartial: Bool { report?.block(.left) != nil || report?.block(.undone) != nil }
    /// Stopped by the user, or by itself: never shown as done.
    private var isCut: Bool { !session.isPreview && (session.ended == nil || report?.stop != nil) }
    private var isGood: Bool { !isPartial && !isCut }
    private var title: String {
        switch (session.action, session.isPreview) {
        case (.clean, true): "Caches scanned"
        case (.clean, false): report?.isWithoutMole == true ? "Moved to the Trash" : isCut ? "Cleaning stopped" : isPartial ? "Partly cleaned" : "Caches cleaned"
        case (_, true): "System checked"
        case (_, false): isCut ? "Tuning stopped" : "System tuned"
        }
    }
    private var figure: String {
        // Mole gives no total for a run that was stopped: the report has it.
        if isCut {
            guard let report else { return "" }
            return session.action == .clean ? bytes(report.block(.removed)?.bytes ?? 0) : fixes(report.block(.improved)?.rows.count ?? 0)
        }
        if let report, report.isWithoutMole { return bytes(report.block(.binned)?.bytes ?? 0) }
        if session.action == .clean { return session.size.flatMap(Run.size) ?? "" }
        return session.items.map(fixes) ?? ""
    }
    private func fixes(_ count: Int) -> String { count == 1 ? "1 fix" : "\(count) fixes" }

    var body: some View {
        Button { if let report { model.open(report) } } label: {
            HStack(spacing: 10) {
                if let action = session.action { IconView(action.icon).foregroundStyle(Theme.secondary) }
                HStack(spacing: 6) {
                    Text(title).font(Theme.label)
                    if !session.isPreview, !isGood { IconView(.warningSolid).foregroundStyle(Mood.Level.warning.fill) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text((session.ended ?? report?.date).map(day) ?? "Interrupted").foregroundStyle(Theme.secondary).frame(width: 150, alignment: .leading)
                Text(figure).monospacedDigit().foregroundStyle(session.isPreview ? Theme.secondary : Mood.Level.good.ink).frame(width: 84, alignment: .trailing)
                IconView(.chevronRight).foregroundStyle(Theme.secondary).opacity(report == nil ? 0 : 1)
            }
            .font(Theme.caption).lineLimit(1)
            .padding(.horizontal, 10).frame(height: 40)
            .background(report != nil && isHovered ? Theme.hover : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .allowsHitTesting(report != nil)
        .help(report == nil ? "" : "See the report")
        .accessibilityElement(children: .combine).accessibilityRemoveTraits(report == nil ? .isButton : [])
    }
}

extension Report {
    /// What a cleanup freed, or a tune-up fixed.
    var gain: String? { action == .optimize ? (count == 0 ? nil : count == 1 ? "1 fix" : "\(count) fixes") : total ?? block(.binned).map { Dustpaw.bytes($0.bytes) } }
}
