import SwiftUI
import WebKit

/// The look of both apps: the one of the Mac, or always the same.
enum Look: String, CaseIterable {
    case light = "Light", dark = "Dark", system = "System"
    static let key = "look"

    /// Nil follows the Mac.
    var appearance: NSAppearance? { self == .system ? nil : NSAppearance(named: self == .dark ? .darkAqua : .aqua) }
    static func saved(in defaults: UserDefaults) -> Look { defaults.string(forKey: key).flatMap(Look.init) ?? .system }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

/// From one look to the other, chosen here or by the Mac: the cat hops, and the new look spreads from its paws when it lands.
@MainActor
final class LookChange {
    private var watch: NSKeyValueObservation?
    /// What the window shows, until the wave starts.
    private var shown = NSApplication.shared.effectiveAppearance
    private var isRunning = false

    init() {
        // Told before the windows are drawn again.
        watch = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in MainActor.assumeIsolated { self?.follow() } }
    }

    private func follow() {
        let main = NSApp.windows.first { $0.identifier?.rawValue == "main" }
        guard let window = main, let view = window.contentView, window.occlusionState.contains(.visible) else {
            // Nobody is looking.
            main?.appearance = nil
            return shown = NSApp.effectiveAppearance
        }
        // SwiftUI takes this back when the look has changed.
        window.appearance = shown.isDark == NSApp.effectiveAppearance.isDark ? nil : shown
        guard window.appearance != nil, !isRunning else { return }
        isRunning = true
        Task {
            await spread(over: view, of: window)
            isRunning = false
            // Another choice, meanwhile.
            follow()
        }
    }

    private func spread(over view: NSView, of window: NSWindow) async {
        let isCalm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, start = ContinuousClock.now
        let cat = CatWebView.current.flatMap { $0.window == window && $0.isInSight ? $0 : nil }, box = cat?.superview
        if let cat, !isCalm {
            cat.play("hop")
            try? await Task.sleep(until: start + .seconds(0.25))
        }
        // The page takes up to 0.2 s to draw: while the cat is in the air. The cat takes a hundredth: when it lands.
        guard let page = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return arrive(in: window) }
        box?.alphaValue = 0
        view.cacheDisplay(in: view.bounds, to: page)
        box?.alphaValue = 1
        if cat != nil, !isCalm { try? await Task.sleep(until: start + .seconds(0.52)) }
        let still = try? await cat?.takeSnapshot(configuration: nil)
        guard shown.isDark != NSApp.effectiveAppearance.isDark else { return }

        // From the bottom left, as the window.
        let seat = box.map { $0.convert($0.bounds, to: nil) }, cover = Cover(frame: view.bounds), old = CALayer(), front = CALayer()
        cover.wantsLayer = true
        (old.frame, old.contents) = (cover.bounds, page.cgImage)
        (front.frame, front.contents) = (seat ?? .zero, still)
        old.addSublayer(front)
        cover.layer?.addSublayer(old)
        view.addSubview(cover)
        arrive(in: window)
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()

        let seconds = isCalm ? 0.2 : 0.7
        if isCalm {
            old.opacity = 0
            old.add(move("opacity", from: 1, seconds), forKey: nil)
        } else {
            // From its paws, or from the menu when there is no cat.
            let origin = seat.map { CGPoint(x: $0.midX, y: $0.minY + $0.height * 0.25) } ?? CGPoint(x: 0, y: view.bounds.height)
            let reach = Self.reach(from: origin, in: view.bounds.size), hole = CAGradientLayer()
            hole.type = .radial
            hole.colors = [CGColor.clear, CGColor.black]
            (hole.startPoint, hole.endPoint) = (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
            hole.frame = CGRect(x: origin.x, y: origin.y, width: 0, height: 0).insetBy(dx: -reach, dy: -reach)
            hole.locations = [1 - Self.edge / reach, 1].map { NSNumber(value: $0) }
            hole.add(move("locations", from: [0, Self.edge / reach], seconds), forKey: nil)
            cover.layer?.mask = hole
        }
        // Nothing of the cover is left to see: a little late is fine.
        try? await Task.sleep(for: .seconds(seconds + 0.05))
        cover.removeFromSuperview()
    }

    private func arrive(in window: NSWindow) {
        shown = NSApp.effectiveAppearance
        window.appearance = nil
    }

    private func move(_ key: String, from start: Any, _ seconds: Double) -> CABasicAnimation {
        let move = CABasicAnimation(keyPath: key)
        (move.fromValue, move.duration, move.timingFunction) = (start, seconds, CAMediaTimingFunction(controlPoints: 0.45, 0, 0.35, 1))
        return move
    }

    /// The soft rim of the wave.
    private nonisolated static let edge = 28.0
    /// From here to the farthest corner, rim included.
    nonisolated static func reach(from origin: CGPoint, in size: CGSize) -> Double {
        hypot(max(origin.x, size.width - origin.x), max(origin.y, size.height - origin.y)) + edge
    }

    /// A picture: clicks go to the page below.
    private final class Cover: NSView { override func hitTest(_ point: NSPoint) -> NSView? { nil } }
}

private extension NSView {
    /// On the lists, the cat is still there, with no opacity.
    var isInSight: Bool { sequence(first: self, next: \.superview).allSatisfy { !$0.isHidden && $0.alphaValue > 0 && $0.layer?.opacity != 0 } }
}
