import SwiftUI

/// The report: what goes, what it changes, and what is left to decide, one card each.
struct ReportView: View {
    let report: Report
    /// Still the one to decide on: Mole's list on disk matches it.
    let isPending: Bool
    @Environment(Model.self) private var model
    @Environment(FilesModel.self) private var files

    var body: some View {
        // Made to fit: the cards get lower, then lose their sentence. Scrolling is only for a list longer than any seen so far.
        // The height is counted: building each size to try it made the window slow to resize.
        GeometryReader { geo in
            let fit = [138, 126, 112, 98, 78].lazy.map(cards).first { $0.tall(in: geo.size.width) <= geo.size.height }
            if let fit { fit } else { ScrollView { cards(112) } }
        }
        .sheet(item: Binding { model.question } set: { model.question = $0 }) { AskView(question: $0) }
        // Already gone when the question takes over: only the user calls it off.
        .sheet(item: Binding { model.closing } set: { if $0 == nil, model.closing != nil { model.callOff() } }) { ClosingView(closing: $0) }
    }

    private func cards(_ height: CGFloat) -> ReportCards { ReportCards(report: report, isPending: isPending, isOld: model.isOld, height: height, doors: files.doors) }
}

/// The report, with cards of this height.
struct ReportCards: View {
    let report: Report
    let isPending: Bool
    let isOld: Bool
    let height: CGFloat
    /// To the user's own files. They are no part of the report: nothing there is ticked, nor counted.
    var doors: [FilesModel.Door] = []
    private var leads: Bool { isPending && report.action == .clean && !doors.isEmpty }

    private var gap: CGFloat { height < 130 ? 10 : 16 }
    /// Advice for today: not on an older report.
    private var advice: String? { isOld ? nil : report.skippedApps.map { "Quit \($0) and scan again to free more." } }
    private var list: String? { isPending ? report.listPath : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: gap) {
            ForEach(report.blocks, id: \.kind) { block in
                // No checkbox for all of "Your call": each one is its own question.
                let isLeft = isPending && block.kind == .leftovers, isBinned = isLeft || isPending && block.kind == .yours && block.rows.contains(where: \.canGo)
                let canPick = isLeft || isPending && report.isPickable && block.kind.goes
                VStack(alignment: .leading, spacing: 8) {
                    BlockTitle(block: block, title: report.action == .optimize && block.kind == .undone ? "Not applied" : isOld && block.kind == .kept ? "Kept that day" : block.kind.title, note: isBinned ? "Goes to the Trash" : "", canPick: canPick)
                    grid(block) { row in
                        if block.kind == .fine { Chip(name: row.name) }
                        else if block.kind == .onDemand { OnDemand(row: row, canRun: report.isPreview && !isOld) }
                        else { CardView(row: row, kind: block.kind, scale: report.heaviest, height: shape(of: block.kind).height, canPick: isPending && report.canPick(row, block.kind)) }
                    }
                }
            }
            if leads {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        IconView(.folderOpen).foregroundStyle(Theme.secondary)
                        Text("Your files").font(Theme.title).accessibilityAddTraits(.isHeader)
                        Text("Choose them in Files").font(Theme.caption).foregroundStyle(Theme.secondary)
                    }
                    .frame(height: 24).accessibilityElement(children: .combine)
                    HStack(spacing: 12) { ForEach(doors, id: \.cut) { DoorLine(door: $0) } }
                }
            }
            if advice != nil || list != nil {
                HStack(alignment: .firstTextBaseline) {
                    if let advice { Text(advice).foregroundStyle(Theme.secondary) }
                    Spacer(minLength: 16)
                    if let list {
                        Button("See the full list") { NSWorkspace.shared.open(URL(fileURLWithPath: list)) }
                            .buttonStyle(.plain).fontWeight(.medium).foregroundStyle(Theme.accent).fixedSize()
                    }
                }
                .font(Theme.caption)
            }
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 12)
    }

    /// How tall `body` is: everything has a set height but the advice, which may take two lines.
    func tall(in width: CGFloat) -> CGFloat {
        var parts = report.blocks.map { block in
            let shape = shape(of: block.kind), lines = CGFloat((block.rows.count + shape.columns - 1) / shape.columns)
            return 32 + max(0, lines * (shape.height + shape.gap) - shape.gap)
        }
        if leads { parts.append(84) }
        if advice != nil || list != nil {
            let room = width - 48 - 16 - (list == nil ? 0 : 100)
            parts.append(ceil(((advice ?? " ") as NSString).boundingRect(with: CGSize(width: room, height: 200), options: .usesLineFragmentOrigin, attributes: [.font: NSFont.systemFont(ofSize: 12)]).height))
        }
        return 16 + parts.reduce(0, +) + gap * CGFloat(max(0, parts.count - 1))
    }

    private func shape(of kind: Report.Kind) -> (height: CGFloat, gap: CGFloat, columns: Int) {
        switch kind {
        case .fine: (30, 6, 4)
        case .onDemand: (52, 12, 2)
        // What went wrong always says why.
        case .left, .failed: (max(height, 112), 12, 4)
        case .undone where report.stop == nil: (max(height, 112), 12, 4)
        default: (report.action == .optimize ? min(height, 126) : height, 12, 4)
        }
    }

    private func grid(_ block: Report.Block, @ViewBuilder cell: @escaping (Report.Row) -> some View) -> some View {
        let shape = shape(of: block.kind), rows = block.rows
        return VStack(spacing: shape.gap) {
            ForEach(Array(stride(from: 0, to: rows.count, by: shape.columns)), id: \.self) { start in
                HStack(spacing: 12) {
                    ForEach(start..<start + shape.columns, id: \.self) { i in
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
        case .leftovers: "AI and dev leftovers"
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
        case .leftovers: (.terminal, Theme.secondary)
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

/// What it is on the left, what to do about it on the right.
private struct Strip<Content: View>: View {
    let icon: Icon, name: String, text: String
    var isLit = false
    @ViewBuilder let content: Content
    var body: some View {
        HStack(spacing: 10) {
            IconView(icon).foregroundStyle(isLit ? Theme.accent : Theme.secondary).frame(width: 30, height: 30).background(isLit ? Theme.selection : Theme.backdrop, in: .rect(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 12.5, weight: .semibold))
                Text(text).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.9).accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            content
        }
        .padding(.horizontal, 11).frame(maxWidth: .infinity).frame(height: 52)
    }
}

/// Leads to the large files or to the duplicates.
private struct DoorLine: View {
    let door: FilesModel.Door
    @Environment(Model.self) private var model
    @Environment(FilesModel.self) private var files
    @State private var isHovered = false

    var body: some View {
        Button { let cut = files.cut; files.cut = door.cut; model.visit(.files) { files.cut = cut } } label: {
            Strip(icon: door.cut == .large ? .hardDrive : .copy, name: door.name, text: door.text, isLit: true) {
                if let size = door.bytes { Text(brief(size)).font(.system(size: 15, weight: .semibold)).tracking(-0.3).monospacedDigit().fixedSize() }
                IconView(.chevronRight).frame(width: 10).foregroundStyle(isHovered ? Theme.accent : Mood.Level.asleep.fill).offset(x: isHovered ? 2 : 0)
            }
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(isHovered ? Theme.accent.opacity(0.4) : Theme.text.opacity(0.1)) }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }
        .accessibilityLabel([door.name, door.bytes.map(brief), door.text, "opens Files"].compactMap { $0 }.joined(separator: ", "))
    }
}

/// Nothing tells whether it is needed: the user runs it alone, when the problem is there.
private struct OnDemand: View {
    let row: Report.Row
    let canRun: Bool
    @State private var worked: Bool?

    var body: some View {
        Strip(icon: Icon.of(row.name), name: row.name, text: row.text) {
            if canRun {
                switch worked {
                case nil: Button("Refresh") { Task { worked = await Self.refresh() } }.buttonStyle(ActionButtonStyle()).fixedSize().accessibilityLabel("Refresh \(row.name)")
                case true?: Label { Text("Refreshed") } icon: { IconView(.circleCheckSolid).foregroundStyle(Mood.Level.good.fill) }.font(Theme.caption)
                case false?: Text("Didn’t work").font(Theme.caption).foregroundStyle(Mood.Level.critical.ink)
                }
            }
        }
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
