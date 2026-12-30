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

/// From one look to the other, chosen here or by the Mac: the new look spreads from the button that was clicked.
@MainActor
final class LookChange {
    private(set) static weak var current: LookChange?
    private var watch: NSKeyValueObservation?
    /// What the window shows, until the wave starts.
    private var shown = NSApplication.shared.effectiveAppearance
    private var isRunning = false
    /// The button, from the top left of the window. Nil when the Mac changes on its own.
    private var origin: CGPoint?

    init() {
        Self.current = self
        // Told before the windows are drawn again.
        watch = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in MainActor.assumeIsolated { self?.follow() } }
    }

    func choose(_ look: Look, from button: CGPoint?) {
        origin = button
        NSApp.appearance = look.appearance
        // Nobody is told when the Mac already has that look.
        follow()
    }

    private func follow() {
        let main = NSApp.windows.first { $0.identifier?.rawValue == "main" }
        guard let window = main, let view = window.contentView, window.occlusionState.contains(.visible) else {
            // Nobody is looking.
            main?.appearance = nil
            return (shown, origin) = (NSApp.effectiveAppearance, nil)
        }
        // SwiftUI takes this back when the look has changed.
        window.appearance = shown.isDark == NSApp.effectiveAppearance.isDark ? nil : shown
        guard window.appearance != nil else { return origin = nil }
        guard !isRunning else { return }
        isRunning = true
        Task {
            await spread(over: view, of: window)
            isRunning = false
            // Another choice, meanwhile.
            follow()
        }
    }

    private func spread(over view: NSView, of window: NSWindow) async {
        let isCalm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let cat = CatWebView.current.flatMap { $0.window == window && $0.isInSight ? $0 : nil }, box = cat?.superview
        // The cat is drawn by another process: its layers may have nothing to copy.
        let portrait = try? await cat?.takeSnapshot(configuration: nil)
        // Back to the first look, meanwhile.
        guard shown.isDark != NSApp.effectiveAppearance.isDark else { return }
        // What the click has just changed is drawn first.
        view.layoutSubtreeIfNeeded()
        CATransaction.flush()
        guard let page = view.layer else { return arrive(in: window) }
        let still = Still.copy(page, without: box?.layer)

        // From the bottom left, as the window.
        let cover = Cover(frame: view.frame), old = CALayer(), front = CALayer()
        cover.wantsLayer = true
        old.frame = cover.bounds
        // Drawn once, then moved around as one picture.
        (old.shouldRasterize, old.rasterizationScale) = (true, window.backingScaleFactor)
        still.position = .zero
        old.addSublayer(still)
        (front.frame, front.contents) = (box.map { $0.convert($0.bounds, to: nil) } ?? .zero, portrait)
        old.addSublayer(front)
        cover.layer?.addSublayer(old)
        // Next to the page, under the three buttons of the window: SwiftUI has its own idea of what goes in its view.
        view.superview?.addSubview(cover, positioned: .above, relativeTo: view)
        cover.needsDisplay = true
        let start = origin.map { CGPoint(x: $0.x, y: cover.bounds.height - $0.y) } ?? CGPoint(x: cover.bounds.midX, y: cover.bounds.midY)
        origin = nil
        arrive(in: window)
        // Both at once: the new look, and its cover.
        window.layoutIfNeeded()
        window.displayIfNeeded()

        let seconds = isCalm ? 0.2 : 0.7
        if isCalm {
            old.opacity = 0
            old.add(move("opacity", from: 1, seconds), forKey: nil)
        } else {
            let reach = Self.reach(from: start, in: view.bounds.size), hole = CAGradientLayer()
            hole.type = .radial
            hole.colors = [CGColor.clear, CGColor.black]
            (hole.startPoint, hole.endPoint) = (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
            hole.frame = CGRect(x: start.x, y: start.y, width: 0, height: 0).insetBy(dx: -reach, dy: -reach)
            hole.locations = [1 - Self.edge / reach, 1].map { NSNumber(value: $0) }
            hole.add(move("locations", from: [0, Self.edge / reach], seconds), forKey: nil)
            cover.layer?.mask = hole
        }
        // The page below too: macOS would draw all its shadows again for every step of the wave.
        (page.rasterizationScale, page.shouldRasterize) = (window.backingScaleFactor, true)
        // Nothing of the cover is left to see: a little late is fine.
        try? await Task.sleep(for: .seconds(seconds + 0.05))
        page.shouldRasterize = false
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

/// A page as it is now, that nothing changes any more. Its layers are copied: drawing them, shadows included, is left to macOS, away from the main thread.
@MainActor
enum Still {
    static func copy(_ old: CALayer, without cat: CALayer? = nil) -> CALayer {
        let render = #selector(CALayer.render(in:)), new: CALayer
        // The dots behind the cat: only that layer knows how to draw what is in it.
        let isAlone = !old.isPicture && type(of: old).instanceMethod(for: render) != CALayer.instanceMethod(for: render)
        if let old = old as? CAShapeLayer {
            let shape = CAShapeLayer()
            (shape.path, shape.fillColor, shape.fillRule, shape.strokeColor) = (old.path, old.fillColor, old.fillRule, old.strokeColor)
            (shape.lineWidth, shape.lineCap, shape.lineJoin, shape.miterLimit) = (old.lineWidth, old.lineCap, old.lineJoin, old.miterLimit)
            (shape.lineDashPattern, shape.lineDashPhase, shape.strokeStart, shape.strokeEnd) = (old.lineDashPattern, old.lineDashPhase, old.strokeStart, old.strokeEnd)
            new = shape
        } else if let old = old as? CAGradientLayer {
            let gradient = CAGradientLayer()
            (gradient.type, gradient.colors, gradient.locations, gradient.startPoint, gradient.endPoint) = (old.type, old.colors, old.locations, old.startPoint, old.endPoint)
            new = gradient
        } else { new = CALayer() }
        (new.bounds, new.position, new.anchorPoint, new.zPosition) = (old.bounds, old.position, old.anchorPoint, old.zPosition)
        (new.transform, new.sublayerTransform, new.isGeometryFlipped) = (old.transform, old.sublayerTransform, old.isGeometryFlipped)
        (new.isHidden, new.opacity, new.allowsGroupOpacity, new.masksToBounds) = (old.isHidden, old.opacity, old.allowsGroupOpacity, old.masksToBounds)
        (new.contents, new.contentsRect, new.contentsCenter, new.contentsScale, new.contentsGravity) = (contents(of: old, isAlone: isAlone), old.contentsRect, old.contentsCenter, old.contentsScale, old.contentsGravity)
        (new.backgroundColor, new.cornerRadius, new.cornerCurve, new.maskedCorners) = (old.backgroundColor, old.cornerRadius, old.cornerCurve, old.maskedCorners)
        (new.borderWidth, new.borderColor, new.filters, new.compositingFilter) = (old.borderWidth, old.borderColor, old.filters, old.compositingFilter)
        (new.shadowColor, new.shadowOpacity, new.shadowOffset, new.shadowRadius, new.shadowPath) = (old.shadowColor, old.shadowOpacity, old.shadowOffset, old.shadowRadius, old.shadowPath)
        // The colour of an icon, and four different corners. Not in the public headers, so checked first.
        for key in ["contentsMultiplyColor", "contentsSwizzle", "cornerRadii", "shadowPathIsBounds"] where old.responds(to: Selector((key))) { new.setValue(old.value(forKey: key), forKey: key) }
        new.mask = old.mask.map { copy($0, without: cat) }
        if !isAlone { new.sublayers = old.sublayers?.filter { $0 !== cat }.map { copy($0, without: cat) } }
        return new
    }
    /// macOS draws the words again in the same place when the look changes: they need a picture of their own.
    private static func contents(of layer: CALayer, isAlone: Bool) -> Any? {
        guard isAlone || layer.contents != nil && !layer.isPicture else { return layer.contents }
        let scale = layer.contentsScale, size = layer.bounds.size, plain = CALayer()
        guard let paper = CGContext(data: nil, width: Int((size.width * scale).rounded(.up)), height: Int((size.height * scale).rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        (plain.bounds, plain.contents, plain.contentsScale, plain.contentsGravity) = (CGRect(origin: .zero, size: size), layer.contents, scale, layer.contentsGravity)
        paper.scaleBy(x: scale, y: scale)
        if isAlone, layer.contentsAreFlipped() { paper.translateBy(x: 0, y: size.height); paper.scaleBy(x: 1, y: -1) }
        (isAlone ? layer : plain).render(in: paper)
        return paper.makeImage()
    }
}

private extension CALayer {
    /// Not a drawing, that can change.
    var isPicture: Bool { contents.map { CFGetTypeID($0 as CFTypeRef) == CGImage.typeID } ?? false }
}
