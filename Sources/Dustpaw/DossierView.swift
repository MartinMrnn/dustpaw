import SwiftUI

/// A question and all it takes to answer it, on one page.
struct DossierView: View {
    let root: Block
    let dossier: Dossier
    let list: () -> Void
    @Environment(AIModel.self) private var ai
    @Environment(Trash.self) private var trash
    @Environment(Model.self) private var model

    var body: some View {
        // Long texts in a small window scroll, and the buttons stay in sight.
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 18) { text; buttons }
            VStack(alignment: .leading, spacing: 12) { ScrollView { text }; buttons.padding(.bottom, 14) }
        }
        .frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 24).padding(.top, 14)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                if let owner = dossier.owner, owner != .unknown { OwnerMark(owner: owner, size: 34) }
                Text(dossier.question).font(.system(size: 19, weight: .semibold)).tracking(-0.3).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            }
            Story(days: dossier.story)
            VStack(alignment: .leading, spacing: 7) {
                ForEach(dossier.proofs, id: \.self) { line(.circleCheckSolid, Mood.Level.good.fill, $0) }
                ForEach(dossier.talks, id: \.self) { line(.warningSolid, Mood.Level.warning.fill, $0) }
            }
            HStack(alignment: .top, spacing: 10) {
                card("Goes: \(brief(dossier.bytes))", dossier.goes, Theme.selection)
                card(dossier.kept > 0 ? "Stays: \(brief(dossier.kept))" : "Stays", dossier.stays, Theme.backdrop)
            }
            .fixedSize(horizontal: false, vertical: true)
            if let disk = ai.disk() { FreeSpace(disk: disk, more: dossier.bytes) }
        }
    }
    private var buttons: some View {
        HStack(spacing: 8) {
            Button("Move \(brief(dossier.bytes)) to the Trash…") { trash.ask(dossier) }.buttonStyle(ActionButtonStyle(kind: .primary)).fixedSize()
            Button("Keep \(dossier.ones.count == 1 ? "it" : "them")") { model.goBack(root) }.buttonStyle(ActionButtonStyle()).fixedSize()
            Spacer(minLength: 0)
            Button(dossier.ones.count == 1 ? "See the details" : "See each one", action: list).buttonStyle(ActionButtonStyle()).fixedSize()
        }
    }
    private func line(_ icon: Icon, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 8) { IconView(icon).foregroundStyle(color); Text(text).font(Theme.body).fixedSize(horizontal: false, vertical: true) }.accessibilityElement(children: .combine)
    }

    private func card(_ title: String, _ lines: [String], _ fill: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.title).monospacedDigit()
            ForEach(lines, id: \.self) { Text($0).font(Theme.body).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(fill, in: .rect(cornerRadius: 11)).accessibilityElement(children: .combine)
    }
}

/// A few dates on a line, up to today.
private struct Story: View {
    let days: [Dossier.Day]
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(days.indices, id: \.self) { index in
                let isLast = index == days.count - 1
                VStack(alignment: .leading, spacing: 7) {
                    ZStack(alignment: .leading) {
                        if !isLast { Rectangle().fill(Theme.accent).frame(height: 2) }
                        Circle().fill(isLast ? Theme.background : Theme.accent).overlay { Circle().strokeBorder(Theme.accent, lineWidth: 2) }.frame(width: 11, height: 11)
                    }
                    .frame(height: 11)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(days[index].when).font(Theme.label)
                        Text(days[index].what).font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            }
        }
    }
}

/// "Free space: 61 GB now, up to 83.8 GB once you empty the Trash."
private struct FreeSpace: View {
    let disk: Disk
    let more: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Two copies may share a part of what they hold.
            Text("Free space: **\(brief(disk.free))** now, up to **\(brief(min(disk.total, disk.free + more)))** once you empty the Trash.").font(Theme.body)
            GeometryReader { geo in
                let part = { (bytes: Int) in geo.size.width * Double(min(max(0, bytes), disk.total)) / Double(disk.total) }, gone = max(4, part(more))
                HStack(spacing: 2) {
                    UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 5).fill(Theme.idle).frame(width: max(0, part(disk.total - disk.free) - gone))
                    Rectangle().fill(Theme.solid).frame(width: gone)
                    UnevenRoundedRectangle(bottomTrailingRadius: 5, topTrailingRadius: 5).fill(Theme.backdrop)
                }
            }
            .frame(height: 12).accessibilityHidden(true)
        }
    }
}
