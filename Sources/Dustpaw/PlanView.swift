import SwiftUI

/// The last word before tools leave or change: all that is about to happen, by who does it. Then the same lines say how it went.
struct PlanView: View {
    let plan: Installers.Plan
    @Environment(Installers.self) private var installers
    @Environment(UpdatesModel.self) private var updates
    @Environment(\.openURL) private var openURL

    private var isAsking: Bool { installers.steps.isEmpty }
    private var isOver: Bool { !isAsking && !installers.isRunning }
    /// Once it is over, only what failed is worth reading.
    private var orders: [Installers.Order] { isOver ? plan.orders.filter { installers.steps[$0.id] != .done } : plan.orders }
    private var lines: Int { orders.count + (isAsking ? plan.big.count + plan.stays.count : 0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 17, weight: .semibold)).multilineTextAlignment(.center).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
            // The window follows the height of what it holds.
            if lines > 9 { ScrollView { groups }.frame(height: 360) } else { groups }
            if isAsking, let note { Text(note).font(Theme.caption).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity) }
            if isAsking, plan.isUpdate, let date = updates.date { checked(date) }
            HStack(spacing: 8) { buttons }
        }
        .padding(18).frame(width: 380).fixedSize()
        .foregroundStyle(Theme.text).background(Theme.background)
        .interactiveDismissDisabled(installers.isRunning)
    }

    @ViewBuilder private var buttons: some View {
        if isAsking {
            Button(plan.orders.isEmpty ? "Close" : "Cancel") { installers.plan = nil }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
            // No key for the red one: Return must never delete.
            if !plan.orders.isEmpty { Button(plan.isUpdate ? "Update" : "Remove") { Task { await installers.go(plan) } }.buttonStyle(ActionButtonStyle(kind: plan.isUpdate ? .primary : .danger)) }
        } else if isOver {
            Button("Done") { installers.plan = nil }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
        } else if plan.orders.count > 1 {
            Button(installers.isStopping ? "Stopping after this one" : "Stop") { installers.stop() }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction).disabled(installers.isStopping)
        }
    }

    private var title: String {
        let shown = orders.isEmpty ? plan.big : orders, what = shown.count == 1 ? shown[0].name : count(shown.isEmpty ? plan.stays.count : shown.count, "tool")
        if isOver { return "\(what) could not be \(plan.isUpdate ? "updated" : "removed")" }
        guard isAsking else { return "\(plan.isUpdate ? "Updating" : "Removing") \(plan.orders.count == 1 ? what : "\(min(plan.orders.count, installers.steps.values.count { $0 != .waiting })) of \(what)")" }
        if orders.isEmpty { return "\(what) \(shown.count == 1 || shown.isEmpty && plan.stays.count == 1 ? "has" : "have") a newer version" }
        return "\(plan.isUpdate ? "Update" : "Remove") \(what)?"
    }

    /// Only what the lines do not say.
    private var note: String? {
        let runs = plan.orders.filter { $0.by != nil }
        if plan.isUpdate {
            let plugins = (plan.orders + plan.big).contains { $0.by == Tool.claude.rawValue }
            return [runs.contains { $0.by == Program.Installer.homebrew.rawValue } ? "Homebrew may also update what they need." : nil, plugins ? "Start Claude Code again to use its new plugins." : nil].compactMap { $0 }.joined(separator: "\n").nonEmpty
        }
        let needs = plan.orders.count == 1 ? plan.orders[0].neededBy : [], isOne = runs.count == 1
        let trash = "\(runs.count < plan.orders.count ? "The others do" : isOne ? "It does" : "They do") not go to the Trash. You can install \(isOne ? "it" : "them") again."
        return [needs.isEmpty ? nil : "\(needs.formatted(.list(type: .and).locale(english))) may stop working.", runs.isEmpty ? nil : trash,
                runs.contains { $0.others > 0 } ? "What came along leaves too, unless something else needs it." : nil].compactMap { $0 }.joined(separator: "\n").nonEmpty
    }

    private func checked(_ date: Date) -> some View {
        HStack(spacing: 5) {
            Text(ago(date, "Checked")).foregroundStyle(Theme.secondary)
            Button("Check again") { installers.plan = nil; Task { await updates.check() } }.buttonStyle(.plain).foregroundStyle(Theme.accent)
        }
        .font(Theme.caption).frame(maxWidth: .infinity)
    }

    // MARK: the lines

    private var groups: some View {
        VStack(alignment: .leading, spacing: 14) {
            // The Trash comes last.
            let hands = orders.reduce(into: [String?]()) { if !$0.contains($1.by) { $0.append($1.by) } }.sorted { ($0 == nil ? 1 : 0) < ($1 == nil ? 1 : 0) }
            ForEach(hands, id: \.self) { hand in
                group(heading(hand), hand == nil ? .trash : plan.isUpdate ? .refresh : .circleXSolid, hand == nil || plan.isUpdate && !isOver ? Theme.secondary : Mood.Level.critical.fill, orders.filter { $0.by == hand }.map { Line($0) })
            }
            if isAsking, !plan.big.isEmpty { group(plan.big.count == 1 ? "A big step: read what is new first" : "Big steps: read what is new first", .warningSolid, Mood.Level.warning.fill, plan.big.map { Line($0, isBig: true) }) }
            if isAsking, !plan.stays.isEmpty { group("Yours to update", .person, Theme.secondary, plan.stays.enumerated().map { Line(id: "\($0)", name: $1.name, why: $1.why) }) }
        }
    }
    private func heading(_ hand: String?) -> String {
        guard let hand else { return "Moved to the Trash" }
        return isOver ? hand : "\(hand) \(plan.isUpdate ? "updates" : "deletes")"
    }

    fileprivate struct Line: Identifiable {
        let id: String, name: String
        var why: String?, value: String?, command: String?
        var big: Installers.Order?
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
    private func row(_ line: Line) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.name).font(Theme.label)
                    if let why = line.why { Text(why).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
                state(line)
            }
            .accessibilityElement(children: line.big == nil || !isAsking ? .combine : .contain)
            if case .failed(let reason) = installers.steps[line.id] {
                Text(reason).font(.system(size: 11.5)).foregroundStyle(Mood.Level.critical.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if isOver, let command = line.command { CommandToCopy(command: command).padding(.bottom, 4) }
            }
        }
        .padding(.vertical, 6)
    }
    @ViewBuilder private func state(_ line: Line) -> some View {
        switch installers.steps[line.id] {
        case .going: ProgressView().controlSize(.small).scaleEffect(0.8).frame(height: 13).accessibilityLabel("At work")
        case .done: IconView(.circleCheckSolid).foregroundStyle(Mood.Level.good.fill).frame(height: 13).accessibilityLabel("Done")
        default:
            if let value = line.value { Text(value).font(Theme.figure).lineLimit(1) }
            if isAsking, let order = line.big { next(order) }
        }
    }
    /// Its news, then it goes with the others.
    private func next(_ order: Installers.Order) -> some View {
        Button(order.news == nil ? "Add" : "What’s new") {
            if let news = order.news { openURL(news) }
            withAnimation(.easeOut(duration: 0.2)) { installers.join(order) }
        }
        .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent)
        .accessibilityLabel(order.news == nil ? "Add \(order.name)" : "What is new in \(order.name)")
    }
}

private extension PlanView.Line {
    init(_ order: Installers.Order, isBig: Bool = false) {
        self.init(id: order.id, name: order.name, value: order.to.map { "\(order.from ?? "") → \($0)" } ?? order.bytes.map(brief), command: order.command, big: isBig ? order : nil)
    }
}
private extension String { var nonEmpty: String? { isEmpty ? nil : self } }

/// Before the first one: what leaves this Mac.
struct AskUpdatesView: View {
    @Environment(UpdatesModel.self) private var updates
    var body: some View {
        VStack(spacing: 12) {
            Text("Check for updates?").font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Text("Dustpaw goes online only when you ask. It sends the names of your tools to the sites they come from, such as npm, PyPI, crates.io, GitHub or the App Store, which also gets your country. Nothing else leaves your Mac.")
                .font(.system(size: 12.5)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Cancel") { updates.isAsking = false }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Check") { updates.isAsking = false; Task { await updates.check() } }.buttonStyle(ActionButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 2)
        }
        .padding(18).frame(width: 320).fixedSize()
        .foregroundStyle(Theme.text).background(Theme.background)
    }
}

/// "Check for updates", then in blue what there is to update.
struct UpdateButton: View {
    var programs: [Program] = [], gear: [Gear] = []
    /// Each one updates in its own way: here, only which.
    var apps: [AppItem] = [], see: () -> Void = {}
    @Environment(AIModel.self) private var ai
    @Environment(Installers.self) private var installers
    @Environment(UpdatesModel.self) private var updates

    var body: some View {
        let late = programs.count { $0.newer(ai.newest) != nil } + gear.count { $0.newer(ai.newest) != nil }, lateApps = apps.count { $0.newer(ai.newest) != nil }
        let words = updateWords((programs as [any Updatable]) + gear + apps, ai.newest)
        // The date goes on.
        TimelineView(.everyMinute) { _ in
            UpdateFace(state: state(late, lateApps, words), said: words.map { "\($0.text), \(ago($0.date, "checked"))" } ?? "", check: updates.click) {
                if late > 0 { installers.update(programs, gear) } else { see() }
            }
        }
    }
    private func state(_ late: Int, _ lateApps: Int, _ words: (text: String, isFine: Bool, date: Date)?) -> UpdateFace.State {
        if late > 0 { return .late("Update \(late)…", isChecking: updates.isChecking) }
        if lateApps > 0 { return .late("See \(count(lateApps, "update"))", isChecking: updates.isChecking) }
        if updates.isChecking { return .checking(words?.date) }
        // It takes its place while the question is open: nobody sees it move.
        guard let words else { return updates.isAsking ? .idle(nil) : .new }
        return updates.isAnswering ? .answer(words.text, isFine: words.isFine, words.date) : .idle(words.date)
    }
}

private struct NarrowKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// In a small window, the titles come first.
    var isNarrow: Bool { get { self[NarrowKey.self] } set { self[NarrowKey.self] = newValue } }
}

/// In the room of the longest it can say: nothing around it moves.
struct UpdateFace: View {
    enum State: Equatable {
        case new, idle(Date?), checking(Date?), answer(String, isFine: Bool, Date), late(String, isChecking: Bool)
    }
    let state: State
    /// The last answer, for the pointer and for VoiceOver.
    var said = ""
    let check: () -> Void, act: () -> Void
    @Environment(\.isNarrow) private var isNarrow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let ask = "Check for updates"

    private var late: (name: String, isChecking: Bool)? { if case .late(let name, let isChecking) = state { (name, isChecking) } else { nil } }

    var body: some View {
        Button {} label: { line(Self.ask, "365d ago") }.buttonStyle(ActionButtonStyle()).fixedSize().hidden().overlay {
            HStack(spacing: 6) {
                // Always the same button: the keyboard and VoiceOver stay on it.
                Button(action: late == nil ? check : act) { label }
                    .buttonStyle(ActionButtonStyle(kind: late == nil ? .plain : .primary)).help(said)
                    .accessibilityLabel(late?.name ?? (isBusy ? "Checking for updates" : Self.ask)).accessibilityValue(said)
                // What someone never updates must not stop the next check.
                if let late {
                    Button(action: check) { Turning(isOn: late.isChecking).foregroundStyle(Theme.secondary).padding(.horizontal, -5) }
                        .buttonStyle(ActionButtonStyle()).fixedSize().help("Check again").accessibilityLabel("Check again")
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: state)
        }
    }
    private var isBusy: Bool { if case .checking = state { true } else { false } }

    @ViewBuilder private var label: some View {
        if let late { Text(late.name).monospacedDigit().minimumScaleFactor(0.85) }
        else if state == .new { HStack(spacing: 7) { IconView(.refresh).foregroundStyle(Theme.secondary); Text(Self.ask) } }
        // One line before, during and after: only what is new in it fades in.
        else { line(shown.text, shown.date.map { briefAgo($0) }, isTurning: isBusy, isFine: shown.isFine) }
    }
    private var shown: (text: String, date: Date?, isFine: Bool) {
        switch state {
        case .answer(let text, let isFine, let date): (text, date, isFine)
        case .checking(let date), .idle(let date): (Self.ask, date, false)
        default: (Self.ask, nil, false)
        }
    }
    /// The icon, the words and the date each keep their place.
    private func line(_ text: String, _ date: String?, isTurning: Bool = false, isFine: Bool = false) -> some View {
        HStack(spacing: 7) {
            Turning(isOn: isTurning).foregroundStyle(Theme.secondary).opacity(isFine ? 0 : 1)
                .overlay { IconView(.circleCheckSolid).foregroundStyle(Mood.Level.good.fill).opacity(isFine ? 1 : 0).scaleEffect(isFine ? 1 : 0.6) }
            next(text)
            // Pointing at the button says it too.
            if !isNarrow { Spacer(minLength: 0); next(date ?? "").font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    /// One text after the other, never two at once.
    private func next(_ text: String) -> some View {
        ZStack { Text(text).id(text).transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1)), removal: .opacity.animation(.easeOut(duration: 0.1)))) }
    }
}

/// The arrows go round while it works.
private struct Turning: View {
    let isOn: Bool
    var body: some View {
        TimelineView(.animation(paused: !isOn)) { time in
            let turn = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9
            IconView(.refresh).rotationEffect(.degrees(isOn ? turn * 360 : 0))
        }
    }
}
