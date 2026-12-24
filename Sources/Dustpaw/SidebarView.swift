import SwiftUI

/// Where everything is, on the left like in other Mac apps.
struct SidebarView: View {
    @Environment(Model.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SidebarItem(page: .overview, icon: .gauge)
            group("Checkup")
            SidebarItem(page: .clean, icon: .brush, selected: .brushSolid)
            SidebarItem(page: .optimize, icon: .sliders)
            SidebarItem(page: .history, icon: .history)
            group("Files")
            SidebarItem(page: .apps, icon: .appWindow)
            SidebarItem(page: .large, icon: .hardDriveMenu)
            SidebarItem(page: .old, icon: .clock)
            SidebarItem(page: .duplicates, icon: .copy)
            group("AI")
            SidebarItem(page: .toolbox, icon: .briefcase, selected: .briefcaseSolid)
            SidebarItem(page: .programs, icon: .terminalMenu, selected: .terminalMenuSolid)
            SidebarItem(page: .conversations, icon: .messages, selected: .messagesSolid)
            SidebarItem(page: .repos, icon: .folderGit, selected: .folderGitSolid)
            Spacer(minLength: 0)
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.snapshot?.hardware.model ?? "Your Mac").font(Theme.label).lineLimit(1)
                    Text(model.isPaused ? "Paused" : model.streamError == nil ? "Live" : "Stopped").font(Theme.caption).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 4)
                Button { model.togglePause() } label: { IconView(model.isPaused ? .play : .pause).frame(width: 32, height: 32).contentShape(.rect) }
                    .buttonStyle(.plain).foregroundStyle(Theme.secondary)
                    .help(model.isPaused ? "Resume monitoring (⌘P)" : "Pause monitoring (⌘P)")
                    .accessibilityLabel(model.isPaused ? "Resume monitoring" : "Pause monitoring")
            }
            .padding(.leading, 10)
        }
        // Under the window's own three buttons.
        .padding(.top, 46).padding(.horizontal, 10).padding(.bottom, 10)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func group(_ title: String) -> some View {
        Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.secondary)
            .padding(.horizontal, 10).padding(.top, 18).padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SidebarItem: View {
    let page: Page
    let icon: Icon
    var selected: Icon?
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private var isOpen: Bool { model.heading == page }
    private var isWorking: Bool { model.isRunning && model.run?.action == page.action }
    private var step: StepRing.Step? {
        guard let action = page.action else { return nil }
        if isWorking { return .running(model.run?.part ?? 0) }
        if model.checked.contains(action) { return .done }
        return model.isRunning ? (model.next == action ? .next : nil) : model.isPointing ? .next : nil
    }
    private var isLinked: Bool { page == .optimize && (step == .next || isWorking && model.run?.isCheckup == true) }
    /// During a full checkup, the background stops 8 pt before the rings: the line between them would cut its edge.
    private var isNarrow: Bool { page.action != nil && model.isRunning && model.run?.isCheckup == true }
    /// What waits for a decision, short for the eye and in full for VoiceOver.
    private var waiting: (short: String, full: String)? {
        guard !isWorking, let report = page.action.flatMap(model.pending) else { return nil }
        if report.action == .clean { return report.total.map { ($0, "\($0) to free up") } }
        return ("\(report.count)", report.count == 1 ? "1 thing to improve" : "\(report.count) things to improve")
    }

    var body: some View {
        Button { model.go(page) } label: {
            HStack(spacing: 9) {
                IconView(isOpen ? selected ?? icon : icon).foregroundStyle(isOpen ? Theme.accent : Theme.secondary)
                Text(page.rawValue).font(.system(size: 13, weight: isOpen ? .semibold : .regular))
                Spacer(minLength: 4)
                ZStack(alignment: .trailing) {
                    if let step { StepRing(step: step, isLinked: isLinked).transition(swap) }
                    else if let waiting { Text(waiting.short).font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit().transition(swap) }
                }
                .animation(.smooth(duration: 0.35).delay(page == .optimize && step == .next ? 0.12 : 0), value: step == nil)
            }
            .padding(.horizontal, 8).frame(height: 32)
            .background {
                Group { if isOpen { RoundedRectangle(cornerRadius: 8).fill(.white).shadow(color: Theme.text.opacity(0.1), radius: 1, y: 1) } else if isHovered { RoundedRectangle(cornerRadius: 8).fill(Theme.track) } }
                    // Wide again once the line has faded.
                    .padding(.trailing, isNarrow ? 30 : 0).animation(reduceMotion ? nil : .smooth(duration: 0.35).delay(isNarrow ? 0 : 0.2), value: isNarrow)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(page.rawValue)
        .accessibilityValue(isWorking ? "In progress" : step == .next ? "Next" : waiting?.full ?? "")
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.go(page) }
    }

    private var swap: AnyTransition { reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity) }
}

/// Where a scan is: an empty ring when its turn comes next, one that fills as Mole goes on, then a check.
private struct StepRing: View {
    enum Step: Equatable { case next, running(Double), done }
    let step: Step
    /// In a checkup, a line comes down from the ring above.
    let isLinked: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var part: Double? {
        switch step {
        case .next: nil
        case .running(let part): part
        case .done: 1
        }
    }

    var body: some View {
        let isDone = step == .done, isNext = step == .next, green = Mood.Level.good.fill
        ZStack {
            Circle().stroke(Theme.edge, lineWidth: 2)
            if let part { Arc(part: part).transition(.opacity.animation(.easeOut(duration: 0.3).delay(isLinked && !reduceMotion ? 0.35 : 0))) }
            Circle().fill(green).padding(-1).scaleEffect(isDone || reduceMotion ? 1 : 0.3).opacity(isDone ? 1 : 0)
            Tick().trim(from: 0, to: isDone ? 1 : 0).stroke(.white, style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25).delay(isDone ? 0.18 : 0), value: isDone)
            // One wave as it closes.
            if isDone, !reduceMotion { Wave(color: green) }
        }
        .frame(width: 14, height: 14)
        .background {
            // 33 pt from one ring to the next.
            Capsule().fill(Theme.edge).overlay(alignment: .top) { Capsule().fill(Theme.accent).frame(height: isNext ? 0 : 13) }
                .frame(width: 2, height: 13).opacity(isLinked ? 1 : 0).offset(y: -16.5)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: isNext)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.4, bounce: 0.4), value: isDone)
    }
}

private struct Arc: View {
    let part: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isTurning = false
    var body: some View {
        // Never empty: it has to be seen turning.
        Circle().trim(from: 0, to: max(0.15, part)).stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .animation(reduceMotion ? nil : .smooth(duration: 0.8), value: part)
            .rotationEffect(.degrees(isTurning ? 270 : -90))
            .animation(reduceMotion ? nil : .linear(duration: 1.2).repeatForever(autoreverses: false), value: isTurning)
            .onAppear { isTurning = !reduceMotion }
    }
}

private struct Tick: Shape {
    func path(in rect: CGRect) -> Path { Path { $0.addLines([CGPoint(x: 4, y: 7.3), CGPoint(x: 6.2, y: 9.5), CGPoint(x: 10.1, y: 5)]) } }
}

private struct Wave: View {
    let color: Color
    @State private var isOut = false
    var body: some View {
        Circle().stroke(color, lineWidth: 1.5).scaleEffect(isOut ? 2 : 1).opacity(isOut ? 0 : 0.6)
            .onAppear { withAnimation(.easeOut(duration: 0.6)) { isOut = true } }
    }
}
