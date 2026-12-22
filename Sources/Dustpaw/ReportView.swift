import SwiftUI

/// The report: what goes, what it changes, and what is left to decide.
struct ReportView: View {
    let report: Report
    /// Still the one to decide on: Mole's list on disk matches it.
    let isPending: Bool

    var body: some View {
        // Made to fit. Scrolling is only for a list longer than any seen so far.
        ViewThatFits(in: .vertical) {
            content(isDense: false)
            content(isDense: true)
            ScrollView { content(isDense: false) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func content(isDense: Bool) -> some View {
        VStack(alignment: .leading, spacing: isDense ? 8 : 14) {
            if let safe = report.block(.safe), let notice = report.block(.notice) {
                PartsBar(parts: [(safe.bytes, Mood.Level.good.fill), (notice.bytes, Mood.Level.warning.fill)], total: safe.bytes + notice.bytes, height: 10)
                    .accessibilityHidden(true)
            }
            ForEach(report.blocks, id: \.kind) { BlockView(block: $0, scale: report.blocks.flatMap(\.rows).map(\.bytes).max() ?? 0, rowHeight: isDense ? 34 : 40, canChoose: isPending && report.choices.count > 1) }
            if report.skippedApps != nil || (isPending && report.listPath != nil) {
                HStack(alignment: .firstTextBaseline) {
                    if let apps = report.skippedApps {
                        Text("Not scanned because they’re open: \(apps). Quit them and scan again to free more.").foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 16)
                    if isPending, let path = report.listPath {
                        Button("See the full list") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                            .buttonStyle(.plain).fontWeight(.medium).foregroundStyle(Theme.accent).fixedSize()
                    }
                }
                .font(Theme.caption)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, isDense ? 12 : 16)
    }
}

extension Report.Kind {
    var title: String {
        switch self {
        case .safe: "Safe to delete"
        case .notice: "Has a side effect"
        case .left: "Not fully cleaned"
        case .removed: "Cleaned"
        case .kept: "Kept, as you chose"
        case .improvement: "Can be improved"
        case .improved: "Improved"
        case .yours: "Your call: Mole won’t touch these"
        case .failed: "Didn’t work"
        case .aside: "Skipped"
        case .fine: "Already in good shape"
        }
    }
    var mark: (icon: String, color: Color) {
        switch self {
        case .safe, .removed, .improved, .fine: ("checkmark.circle.fill", Mood.Level.good.fill)
        case .notice, .left: ("exclamationmark.triangle.fill", Mood.Level.warning.fill)
        case .improvement: ("sparkles", Theme.accent)
        case .yours: ("hand.raised.fill", Theme.secondary)
        case .kept: ("lock.fill", Theme.secondary)
        case .failed: ("xmark.circle.fill", Mood.Level.critical.fill)
        case .aside: ("minus.circle.fill", Theme.neutral)
        }
    }
}

private struct BlockView: View {
    let block: Report.Block
    let scale: Double
    let rowHeight: CGFloat
    /// Several verdicts can be cleaned: each gets a checkbox.
    let canChoose: Bool
    @Environment(Model.self) private var model

    private var isChoice: Bool { canChoose && (block.kind == .safe || block.kind == .notice) }
    /// Grey bars stay on the disk, blue ones go or are gone.
    private var stays: Bool { block.kind == .yours || block.kind == .kept || (isChoice && !model.selection.contains(block.kind)) }

    private var icon: some View {
        Image(systemName: block.kind.mark.icon).font(.system(size: 13)).foregroundStyle(block.kind.mark.color).frame(width: 16).accessibilityHidden(true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                if isChoice {
                    Toggle(isOn: Binding { model.selection.contains(block.kind) } set: { if $0 { model.selection.insert(block.kind) } else { model.selection.remove(block.kind) } }) {
                        HStack(spacing: 7) { Text(block.kind.title).font(Theme.title); icon }.padding(.leading, 1)
                    }
                    .toggleStyle(.checkbox).tint(Theme.accent)
                    .help("Check to clean, uncheck to keep")
                } else {
                    icon
                    Text(block.kind.title).font(Theme.title)
                }
                Spacer()
                if block.bytes > 0 { Text(bytes(block.bytes)).font(Theme.title).monospacedDigit() }
            }
            .padding(.bottom, 4)
            .accessibilityElement(children: isChoice ? .contain : .combine).accessibilityAddTraits(.isHeader)
            switch block.kind {
            case .fine:
                Text(block.rows.map(\.name).joined(separator: ", ") + ".").font(Theme.caption).foregroundStyle(Theme.secondary).padding(.leading, 23)
            case .aside:
                ForEach(block.rows, id: \.name) { row in
                    HStack(spacing: 8) { Text(row.name); Text(row.text).foregroundStyle(Theme.secondary) }
                        .font(Theme.caption).lineLimit(1).frame(height: 20).padding(.leading, 23)
                        .accessibilityElement(children: .combine)
                }
            default:
                ForEach(block.rows.indices, id: \.self) { i in
                    if i > 0 { Theme.line.frame(height: 1).padding(.leading, 23) }
                    row(block.rows[i])
                }
            }
        }
    }

    private func row(_ row: Report.Row) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.name).font(Theme.label).fixedSize()
                    Text(row.contents).font(Theme.caption).foregroundStyle(Theme.secondary).truncationMode(.tail)
                }
                if !row.text.isEmpty { Text(row.text).font(Theme.caption).foregroundStyle(Theme.secondary) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if scale > 0 {
                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: 3).fill(stays ? Color(hex: 0xAFB8C1) : Theme.accent)
                        .frame(width: row.bytes > 0 ? max(2, geo.size.width * row.bytes / scale) : 0)
                }
                .frame(width: 96, height: 8)
                .accessibilityHidden(true)
                Text(row.bytes > 0 ? bytes(row.bytes) : "").font(Theme.figure).frame(width: 72, alignment: .trailing)
            }
        }
        .frame(height: rowHeight)
        .padding(.leading, 23)
        .accessibilityElement(children: .combine)
    }
}
