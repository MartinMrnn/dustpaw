import SwiftUI

/// The last word before tools leave: all that goes, by who deletes it. Then the same lines say how it went.
struct RemoveView: View {
    let plan: Installers.Plan
    @Environment(Installers.self) private var installers

    private var isAsking: Bool { installers.steps.isEmpty }
    private var isOver: Bool { !isAsking && !installers.isRunning }
    /// Once it is over, only what did not go is worth reading.
    private var orders: [Installers.Order] { isOver ? plan.orders.filter { installers.steps[$0.id] != .done } : plan.orders }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 17, weight: .semibold)).multilineTextAlignment(.center).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
            // The window follows the height of what it holds.
            if orders.count + (isAsking ? plan.stays.count : 0) > 9 { ScrollView { groups }.frame(height: 360) } else { groups }
            if isAsking, let note { Text(note).font(Theme.caption).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity) }
            HStack(spacing: 8) {
                if isAsking {
                    Button("Cancel") { installers.plan = nil }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
                    // No key for this one: Return must never delete.
                    Button("Remove") { Task { await installers.go(plan) } }.buttonStyle(ActionButtonStyle(kind: .danger))
                } else if isOver {
                    Button("Done") { installers.plan = nil }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
                } else if plan.orders.count > 1 {
                    Button(installers.isStopping ? "Stopping after this one" : "Stop") { installers.stop() }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction).disabled(installers.isStopping)
                }
            }
        }
        .padding(18).frame(width: 380).fixedSize()
        .foregroundStyle(Theme.text).background(.white)
        .interactiveDismissDisabled(installers.isRunning)
    }

    private var title: String {
        let what = orders.count == 1 ? orders[0].name : count(orders.count, "tool")
        return isAsking ? "Remove \(what)?" : isOver ? "\(what) could not be removed" : "Removing \(plan.orders.count == 1 ? what : "\(min(plan.orders.count, installers.steps.values.count { $0 != .waiting })) of \(what)")"
    }

    /// Only what the lines do not say.
    private var note: String? {
        let runs = plan.orders.filter { $0.by != nil }, needs = plan.orders.count == 1 ? plan.orders[0].neededBy : []
        let lines = [needs.isEmpty ? nil : "\(needs.formatted(.list(type: .and).locale(english))) may stop working.",
                     runs.isEmpty ? nil : "\(runs.count == plan.orders.count ? (runs.count == 1 ? "It does" : "They do") : "The others do") not go to the Trash. You can install \(runs.count == 1 ? "it" : "them") again.",
                     runs.contains { $0.others > 0 } ? "What came along leaves too, unless something else needs it." : nil].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private var groups: some View {
        VStack(alignment: .leading, spacing: 14) {
            let hands = orders.reduce(into: [String?]()) { if !$0.contains($1.by) { $0.append($1.by) } }.sorted { ($0 == nil ? 1 : 0) < ($1 == nil ? 1 : 0) }
            ForEach(hands, id: \.self) { hand in
                group(hand.map { isOver ? $0 : "\($0) deletes" } ?? "Moved to the Trash", hand == nil ? .trash : .circleXSolid, hand == nil ? Theme.secondary : Mood.Level.critical.fill, orders.filter { $0.by == hand }.map(Line.init))
            }
            if isAsking, !plan.stays.isEmpty { group(plan.stays.count == 1 ? "One stays" : "\(plan.stays.count) stay", .circleCheckSolid, Mood.Level.good.fill, plan.stays.map { Line(id: $0.name, name: $0.name, why: $0.why) }) }
        }
    }

    fileprivate struct Line: Identifiable {
        let id: String, name: String
        var why: String?, bytes: Int?, command: String?
    }
    private func group(_ title: String, _ icon: Icon, _ color: Color, _ lines: [Line]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) { IconView(icon).foregroundStyle(color); Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary) }.accessibilityElement(children: .combine)
            VStack(spacing: 0) {
                ForEach(lines) { line in
                    if line.id != lines.first?.id { Rectangle().fill(Theme.text.opacity(0.06)).frame(height: 1) }
                    row(line)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 2)
            .background(Theme.backdrop, in: .rect(cornerRadius: 9))
        }
    }
    @ViewBuilder private func row(_ line: Line) -> some View {
        let step = installers.steps[line.id]
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.name).font(Theme.label)
                    if let why = line.why { Text(why).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
                switch step {
                case .going: ProgressView().controlSize(.small).scaleEffect(0.8).frame(height: 13).accessibilityLabel("Removing")
                case .done: IconView(.circleCheckSolid).foregroundStyle(Mood.Level.good.fill).frame(height: 13).accessibilityLabel("Removed")
                default: if let bytes = line.bytes { Text(brief(bytes)).font(Theme.figure) }
                }
            }
            .accessibilityElement(children: .combine)
            if case .failed(let reason) = step {
                Text(reason).font(.system(size: 11.5)).foregroundStyle(Mood.Level.critical.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if isOver, let command = line.command { CommandToCopy(command: command).padding(.bottom, 4) }
            }
        }
        .padding(.vertical, 6)
    }
}

private extension RemoveView.Line {
    init(_ order: Installers.Order) { self.init(id: order.id, name: order.name, bytes: order.bytes, command: order.command) }
}
