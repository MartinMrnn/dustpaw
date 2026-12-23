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
    @State private var isHovered = false

    private var isOpen: Bool { model.heading == page }
    private var isWorking: Bool { model.isRunning && model.run?.action == page.action }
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
                if isWorking { ProgressView().controlSize(.mini) }
                if let waiting { Text(waiting.short).font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit() }
            }
            .padding(.horizontal, 8).frame(height: 32)
            .background { if isOpen { RoundedRectangle(cornerRadius: 8).fill(.white).shadow(color: Theme.text.opacity(0.1), radius: 1, y: 1) } else if isHovered { RoundedRectangle(cornerRadius: 8).fill(Theme.track) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(page.rawValue)
        .accessibilityValue(isWorking ? "In progress" : waiting?.full ?? "")
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.go(page) }
    }
}
