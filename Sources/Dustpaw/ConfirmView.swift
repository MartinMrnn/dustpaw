import SwiftUI

/// The last word before a cleanup: everything that goes, line by line.
struct ConfirmView: View {
    let report: Report
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var rows: [Report.Row] { report.choices.flatMap(\.rows).filter { !report.isPickable || $0.picks.contains(where: model.selection.contains) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Delete \(report.amount(of: model.selection))?").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) { IconView(.circleXSolid).foregroundStyle(Mood.Level.critical.fill); Text("Deleted for good").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary) }
                    .accessibilityElement(children: .combine)
                VStack(spacing: 0) {
                    ForEach(rows, id: \.name) { row in
                        if row.name != rows.first?.name { Rectangle().fill(Theme.text.opacity(0.06)).frame(height: 1) }
                        line(row)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 2)
                .background(Theme.backdrop, in: .rect(cornerRadius: 9))
            }
            Text("Your installed apps stay.").font(Theme.caption).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity)
            HStack(spacing: 8) {
                Button("Cancel") { dismiss() }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
                // No key for this one: Return must never delete.
                Button("Delete") { dismiss(); model.apply() }.buttonStyle(ActionButtonStyle(kind: .danger))
            }
        }
        .padding(18).frame(width: 344)
        .foregroundStyle(Theme.text).background(.white)
    }

    private func line(_ row: Report.Row) -> some View {
        let files = (row.files ?? []).filter { model.selection.contains(.init(card: row.name, file: $0.name)) }, isPartial = report.isPickable && files.count < row.files?.count ?? 0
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
