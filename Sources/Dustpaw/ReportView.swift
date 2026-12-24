import SwiftUI

/// The report: what goes, what it changes, and what is left to decide, one card each.
struct ReportView: View {
    let report: Report
    /// Still the one to decide on: Mole's list on disk matches it.
    let isPending: Bool
    @Environment(Model.self) private var model

    var body: some View {
        // Made to fit: the cards get lower, then lose their sentence. Scrolling is only for a list longer than any seen so far.
        ViewThatFits(in: .vertical) {
            content(138)
            content(126)
            content(112)
            content(98)
            content(78)
            ScrollView { content(112) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .sheet(item: Binding { model.question } set: { model.question = $0 }) { AskView(question: $0) }
        .alert(model.refusal ?? "", isPresented: Binding { model.refusal != nil } set: { if !$0 { model.refusal = nil } }) {}
    }

    private func content(_ height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: height < 130 ? 10 : 16) {
            ForEach(report.blocks, id: \.kind) { block in
                // No checkbox for all of "Your call": each one is its own question.
                let canPick = isPending && report.isPickable && block.kind.goes, isAsked = isPending && block.kind == .yours && block.rows.contains(where: \.canGo)
                VStack(alignment: .leading, spacing: 8) {
                    BlockTitle(block: block, title: report.action == .optimize && block.kind == .undone ? "Not applied" : model.isOld && block.kind == .kept ? "Kept that day" : block.kind.title, note: isAsked ? "Goes to the Trash" : "", canPick: canPick)
                    if block.kind == .fine {
                        grid(block.rows, spacing: 6) { Chip(name: $0.name) }
                    } else if block.kind == .onDemand {
                        grid(block.rows, spacing: 12, columns: 2) { OnDemand(row: $0, canRun: report.isPreview && !model.isOld) }
                    } else {
                        grid(block.rows, spacing: 12) { CardView(row: $0, kind: block.kind, scale: report.heaviest, height: self.height(of: block.kind, height), canPick: isPending && report.canPick($0, block.kind)) }
                    }
                }
            }
            // Advice for today: not on an older report.
            let apps = model.isOld ? nil : report.skippedApps
            if apps != nil || (isPending && report.listPath != nil) {
                HStack(alignment: .firstTextBaseline) {
                    if let apps { Text("Quit \(apps) and scan again to free more.").foregroundStyle(Theme.secondary) }
                    Spacer(minLength: 16)
                    if isPending, let path = report.listPath {
                        Button("See the full list") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                            .buttonStyle(.plain).fontWeight(.medium).foregroundStyle(Theme.accent).fixedSize()
                    }
                }
                .font(Theme.caption)
            }
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 12)
    }

    private func height(of kind: Report.Kind, _ height: CGFloat) -> CGFloat {
        // What went wrong always says why.
        if kind == .left || kind == .failed || (kind == .undone && report.stop == nil) { return max(height, 112) }
        return report.action == .optimize ? min(height, 126) : height
    }

    private func grid(_ rows: [Report.Row], spacing: CGFloat, columns: Int = 4, @ViewBuilder cell: @escaping (Report.Row) -> some View) -> some View {
        VStack(spacing: spacing) {
            ForEach(Array(stride(from: 0, to: rows.count, by: columns)), id: \.self) { start in
                HStack(spacing: 12) {
                    ForEach(start..<start + columns, id: \.self) { i in
                        // An empty place keeps the others at the same width.
                        if i < rows.count { cell(rows[i]) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                    }
                }
            }
        }
    }
}

extension Report.Kind {
    var title: String {
        switch self {
        case .safe: "Safe to delete"
        case .notice: "Has a side effect"
        case .left: "Not fully cleaned"
        case .undone: "Not deleted"
        case .removed: "Cleaned"
        case .binned: "In the Trash"
        case .kept: "Kept"
        case .improvement: "Can be improved"
        case .improved: "Improved"
        case .yours: "Your call"
        case .failed: "Didn’t work"
        case .aside: "Skipped"
        case .fine: "Already in good shape"
        case .onDemand: "Only if you need it"
        }
    }
    var mark: (icon: Icon, color: Color) {
        switch self {
        case .safe, .removed, .improved, .fine: (.circleCheckSolid, Mood.Level.good.fill)
        case .notice, .left: (.warningSolid, Mood.Level.warning.fill)
        case .improvement: (.sparklesSolid, Theme.accent)
        case .yours: (.handSolid, Theme.secondary)
        case .kept: (.lockSolid, Theme.secondary)
        case .onDemand: (.info, Theme.secondary)
        case .binned: (.trash, Theme.secondary)
        case .failed: (.circleXSolid, Mood.Level.critical.fill)
        case .aside, .undone: (.circleMinusSolid, Theme.neutral)
        }
    }
}

private struct BlockTitle: View {
    let block: Report.Block
    let title: String
    let note: String
    let canPick: Bool

    var body: some View {
        HStack(spacing: 7) {
            if canPick { PickBox(picks: block.rows.flatMap(\.picks), label: "\(title), \(bytes(block.bytes))") }
            IconView(block.kind.mark.icon).foregroundStyle(block.kind.mark.color)
            Text(title).font(Theme.title).accessibilityAddTraits(.isHeader)
            if !note.isEmpty { Text(note).font(Theme.caption).foregroundStyle(Theme.secondary) }
            Spacer()
            if block.bytes > 0 { Text(bytes(block.bytes)).font(Theme.title).monospacedDigit() }
        }
        .frame(height: 24)
        .accessibilityElement(children: canPick ? .contain : .combine)
    }
}

/// Nothing to do there: its name is enough.
private struct Chip: View {
    let name: String
    var body: some View {
        HStack(spacing: 6) {
            IconView(.circleCheckSolid).foregroundStyle(Mood.Level.good.fill)
            Text(name).font(.system(size: 11.5)).lineLimit(1).minimumScaleFactor(0.9)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8).frame(maxWidth: .infinity).frame(height: 30)
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.text.opacity(0.1)) }
        .accessibilityElement(children: .combine)
    }
}

/// Nothing tells whether it is needed: the user runs it alone, when the problem is there.
private struct OnDemand: View {
    let row: Report.Row
    let canRun: Bool
    @State private var worked: Bool?

    var body: some View {
        HStack(spacing: 10) {
            IconView(Icon.of(row.name)).foregroundStyle(Theme.secondary).frame(width: 30, height: 30).background(Theme.backdrop, in: .rect(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name).font(.system(size: 12.5, weight: .semibold))
                Text(row.text).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
            }
            .lineLimit(1).accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            if canRun {
                switch worked {
                case nil: Button("Refresh") { Task { worked = await Self.refresh() } }.buttonStyle(ActionButtonStyle()).fixedSize().accessibilityLabel("Refresh \(row.name)")
                case true?: Label { Text("Refreshed") } icon: { IconView(.circleCheckSolid).foregroundStyle(Mood.Level.good.fill) }.font(Theme.caption)
                case false?: Text("Didn’t work").font(Theme.caption).foregroundStyle(Mood.Level.critical.ink)
                }
            }
        }
        .padding(.horizontal, 11).frame(maxWidth: .infinity).frame(height: 52)
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.text.opacity(0.1)) }
    }

    /// The two commands Mole runs for it. They need no password and delete no file of the user.
    private static func refresh() async -> Bool {
        do {
            for arguments in [["-r", "cache"], ["-r"]] { for try await _ in Mole.lines(arguments, executable: "/usr/bin/qlmanage") {} }
            return true
        } catch { return false }
    }
}
