import SwiftUI

/// Everything Mole did, newest first.
struct HistoryView: View {
    @Environment(Model.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("History").font(.system(size: 22, weight: .semibold)).padding(.horizontal, 24).accessibilityAddTraits(.isHeader)
            Text(model.history.isEmpty ? "Your scans and cleanups will show up here."
                 : model.history.contains { model.report(for: $0) != nil } ? "Click a line with an arrow to read its report again." : "Your scans and cleanups, newest first.")
                .font(Theme.body).foregroundStyle(Theme.secondary).padding(.horizontal, 24).padding(.top, 2).padding(.bottom, 14)
            ScrollView {
                // The rows add 10 pt of their own: the text lines up with the title, the hover sticks out.
                LazyVStack(spacing: 2) { ForEach(model.history) { HistoryRow(session: $0, report: model.report(for: $0)) } }.padding(.horizontal, 14)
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
                IconView(session.isPreview ? .search : isPartial ? .warningSolid : .check)
                    .foregroundStyle(session.isPreview ? Theme.secondary : isPartial ? Mood.Level.warning.fill : Mood.Level.good.fill)
                Text(title).font(Theme.label).frame(maxWidth: .infinity, alignment: .leading)
                Text(session.ended.map(day) ?? "Interrupted").foregroundStyle(Theme.secondary).frame(width: 150, alignment: .leading)
                Text(figure).monospacedDigit().foregroundStyle(session.isPreview ? Theme.secondary : Mood.Level.good.ink).frame(width: 84, alignment: .trailing)
                IconView(.chevronRight).foregroundStyle(Theme.secondary).opacity(report == nil ? 0 : 1)
            }
            .font(Theme.caption).lineLimit(1)
            .padding(.horizontal, 10).frame(height: 40)
            .background(report != nil && isHovered ? Theme.backdrop : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .allowsHitTesting(report != nil)
        .help(report == nil ? "" : "See the report")
        .accessibilityElement(children: .combine)
    }
}
