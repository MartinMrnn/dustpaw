import SwiftUI

/// Time to clean the screen and the keyboard: every screen is black, and the keys do nothing.
/// macOS keeps the ones for the sound, the light and the power: taking them would ask for a permission.
@MainActor
final class Wipe {
    /// `wait`: how long macOS may take to give the keys.
    nonisolated static let seconds = 30, hold = 2.0, wait = 0.5
    private static var now: Wipe?
    private var windows: [NSWindow] = []
    private let state = WipeState()
    private var work: Task<Void, Never>?
    private let options = NSApp.presentationOptions, before = NSWorkspace.shared.frontmostApplication

    static func start() {
        guard now == nil else { return }
        now = Wipe()
    }
    private init() {
        // Neither another app, nor the Dock, nor the menus.
        NSApp.activate(ignoringOtherApps: true)
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableAppleMenu, .disableProcessSwitching, .disableForceQuit, .disableSessionTermination, .disableHideApplication]
        windows = NSScreen.screens.enumerated().map { index, screen in
            let window = DeafWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.state = state
            window.isReleasedWhenClosed = false
            (window.level, window.backgroundColor) = (.screenSaver, .black)
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.contentView = NSHostingView(rootView: WipeView(state: state, hasWords: index == 0))
            window.setFrame(screen.frame, display: true)
            return window
        }
        windows.forEach { $0.orderFrontRegardless() }
        windows.first?.makeKey()
        NSCursor.hide()
        work = Task { [weak self] in
            let start = Date()
            while let self, !Task.isCancelled {
                state.left = Self.left(start, held: state.held, hasKeys: NSApp.isActive && windows.contains(where: \.isKeyWindow))
                if state.left == 0 { return stop() }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
    /// In seconds. 0 when time is up, or once Escape was held long enough: wiping it is not holding it.
    /// Also when the keys go to another app, that nobody sees: macOS can refuse them, or take them back.
    nonisolated static func left(_ start: Date, held: Date?, hasKeys: Bool, now: Date = .now) -> Int {
        if !hasKeys, now.timeIntervalSince(start) >= wait { return 0 }
        if let held, now.timeIntervalSince(held) >= hold { return 0 }
        return max(0, seconds - Int(now.timeIntervalSince(start)))
    }
    private func stop() {
        work?.cancel()
        NSCursor.unhide()
        NSApp.presentationOptions = options
        windows.forEach { $0.orderOut(nil) }
        windows = []
        Self.now = nil
        // The app of before takes the keyboard back, unless another one already did.
        guard NSApp.isActive, let before, before != .current else { return }
        NSApp.yieldActivation(to: before)
        before.activate()
    }

    /// A hand still on the mouse would turn it on again.
    static func turnScreenOff() {
        Task {
            try? await Task.sleep(for: .seconds(1))
            _ = try? await Mole.output(["displaysleepnow"], executable: "/usr/bin/pmset")
        }
    }
}

@MainActor @Observable
private final class WipeState {
    var left = Wipe.seconds
    /// Since when Escape is down.
    var held: Date?
}

/// Takes every key and every click, and does nothing with them.
private final class DeafWindow: NSWindow {
    var state: WipeState?
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown where event.keyCode == 53: if state?.held == nil { state?.held = .now }
        case .keyUp where event.keyCode == 53: state?.held = nil
        case .keyDown, .keyUp, .flagsChanged, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .scrollWheel, .swipe, .magnify: break
        default: super.sendEvent(event)
        }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { true }
}

private struct WipeView: View {
    let state: WipeState, hasWords: Bool
    var body: some View {
        ZStack {
            Color.black
            if hasWords {
                VStack(spacing: 6) {
                    Text("\(state.left)").font(.system(size: 64, weight: .semibold)).monospacedDigit()
                    Text("Wipe your screen and keyboard").font(.system(size: 15, weight: .medium))
                    Text("Hold esc to stop").font(Theme.label).foregroundStyle(.white.opacity(0.6)).padding(.top, 28)
                }
                .foregroundStyle(.white).accessibilityElement(children: .combine)
            }
        }
        .ignoresSafeArea()
    }
}
