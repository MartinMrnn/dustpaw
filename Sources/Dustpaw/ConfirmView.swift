import SwiftUI

/// The last word before a cleanup: everything that goes, line by line.
struct ConfirmView: View {
    let report: Report
    let confirm: () -> Void
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var deleted: [Report.Row] { report.choices.flatMap(\.rows).filter { !report.isPickable || $0.picks.contains(where: model.selection.contains) } }
    private var binned: [Report.Row] { report.own.filter { $0.canGo && $0.picks.contains(where: model.selection.contains) } }

    private var title: String {
        let amount = report.amount(of: model.selection)
        return deleted.isEmpty ? "Move \(amount) to the Trash?" : binned.isEmpty ? "Delete \(amount)?" : "Clean \(amount)?"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
            group("Deleted for good", .circleXSolid, Mood.Level.critical.fill, deleted, isPartial: report.isPickable)
            group("Moved to the Trash", .trash, Theme.secondary, binned, isPartial: true)
            if !binned.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(report.talks(model.selection), id: \.self) { Text($0).foregroundStyle(Mood.Level.warning.ink) }
                    Text(Removal.back).foregroundStyle(Theme.secondary)
                }
                .font(Theme.caption).fixedSize(horizontal: false, vertical: true).padding(.top, -6)
            }
            Text("Your installed apps stay.").font(Theme.caption).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity)
            HStack(spacing: 8) {
                Button("Cancel") { dismiss() }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
                // No key for this one: Return must never delete.
                Button(deleted.isEmpty ? "Move to Trash" : "Delete") { confirm(); dismiss() }.buttonStyle(ActionButtonStyle(kind: .danger))
            }
        }
        .padding(18).frame(width: 344)
        .foregroundStyle(Theme.text).background(Theme.background)
    }

    @ViewBuilder private func group(_ title: String, _ icon: Icon, _ color: Color, _ rows: [Report.Row], isPartial: Bool) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) { IconView(icon).foregroundStyle(color); Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary) }
                    .accessibilityElement(children: .combine)
                VStack(spacing: 0) {
                    ForEach(rows, id: \.name) { row in
                        if row.name != rows.first?.name { Rectangle().fill(Theme.text.opacity(0.06)).frame(height: 1) }
                        line(row, isPartial: isPartial)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 2)
                .background(Theme.backdrop, in: .rect(cornerRadius: 9))
            }
        }
    }
    /// `isPartial` when its files are picked one by one.
    private func line(_ row: Report.Row, isPartial: Bool) -> some View {
        let files = (row.files ?? []).filter { model.selection.contains(.init(card: row.name, file: $0.name)) }, isPartial = isPartial && files.count < row.files?.count ?? 0
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name).font(Theme.label)
                if isPartial { Text(files.map(\.name).joined(separator: ", ")).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).lineLimit(3) }
            }
            Spacer(minLength: 0)
            Text(bytes(isPartial ? files.reduce(0) { $0 + $1.bytes } : row.bytes)).font(Theme.figure)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// Before the box of something the user made gets ticked.
struct AskView: View {
    let question: YourCall.Question
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: -7) { ForEach(question.files.prefix(3)) { FileSheet(file: $0, card: question.card, height: 44) } }.padding(.top, 2)
            Text("Include \(question.name)?").font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            VStack(spacing: 8) {
                if !question.text.isEmpty { Text(question.text) }
                Text("\(bytes(question.bytes)) will go to the Trash.")
            }
            .font(.system(size: 12.5)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Cancel") { dismiss() }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Include") { model.include(question); dismiss() }.buttonStyle(ActionButtonStyle(kind: .primary))
            }
            .padding(.top, 2)
        }
        .padding(18).frame(width: 308)
        .foregroundStyle(Theme.text).background(Theme.background)
    }
}
