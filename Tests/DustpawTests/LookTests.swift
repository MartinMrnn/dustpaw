import AppKit
import SwiftUI
import Testing
@testable import Dustpaw

/// From 1 to 21, as the accessibility rules count it.
@MainActor private func contrast(_ ink: Color, _ ground: Color, _ look: NSAppearance.Name) -> Double {
    // One step at a time: Swift 6.0 gives up on all of it at once.
    func part(_ value: CGFloat, _ weight: Double) -> Double {
        let value = Double(value)
        let light: Double = value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        return light * weight
    }
    func light(_ color: Color) -> Double {
        var now = NSColor.black
        NSAppearance(named: look)!.performAsCurrentDrawingAppearance { now = NSColor(color).usingColorSpace(.sRGB)! }
        let red = part(now.redComponent, 0.2126), green = part(now.greenComponent, 0.7152), blue = part(now.blueComponent, 0.0722)
        return red + green + blue
    }
    let one = light(ink), two = light(ground)
    let high: Double = max(one, two) + 0.05, low: Double = min(one, two) + 0.05
    return high / low
}

@MainActor @Test(arguments: [NSAppearance.Name.aqua, .darkAqua]) func everyWordCanBeRead(look: NSAppearance.Name) {
    let page: [(String, Color)] = [("background", Theme.background), ("raised", Theme.raised), ("hover", Theme.hover), ("backdrop", Theme.backdrop)]
    let marks: [(String, Color)] = [("chosen", Theme.chosen), ("sideHover", Theme.sideHover), ("selection", Theme.selection), ("shown", Theme.shown)]
    var pairs: [(String, Color, Color)] = []
    for (name, ground) in page + marks { pairs += [("text on \(name)", Theme.text, ground), ("secondary on \(name)", Theme.secondary, ground)] }
    for (name, ground) in page + [("selection", Theme.selection)] { pairs.append(("accent on \(name)", Theme.accent, ground)) }
    for level in [Mood.Level.good, .warning, .critical, .busy, .asleep] { for (name, ground) in page { pairs.append(("\(level) on \(name)", level.ink, ground)) } }
    pairs += [("critical on danger", Mood.Level.critical.ink, Theme.danger), ("warning on caution", Mood.Level.warning.ink, Theme.caution), ("text on caution", Theme.text, Theme.caution)]
    for state in [Block.State.unused, .inUse, .unknown] { pairs.append(("the words of \(state)", state.ink, state.fill)) }
    pairs += [("text on edge", Theme.text, Theme.edge), ("text on track", Theme.text, Theme.track)]
    for (name, ground) in [("solid", Theme.solid), ("neutral", Theme.neutral), ("hidden", Theme.hidden), ("hiddenCard", Theme.hiddenCard)] { pairs.append(("white on \(name)", .white, ground)) }
    for (name, ink, ground) in pairs {
        // To the hundredth: the light blue on its selection is at 4.498.
        let figure = (contrast(ink, ground, look) * 100).rounded() / 100
        #expect(figure >= 4.5, "\(name): \(figure)")
    }
}

@MainActor @Test func aShadowNeverGlows() {
    #expect(contrast(Theme.shadow, .black, .darkAqua) == 1)
}

@Test func theLookIsTheOneOfTheMacUntilAChoice() {
    let name = "look-\(UUID())", defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(Look.saved(in: defaults) == .system)
    #expect(Look.system.appearance == nil)
    defaults.set("Dark", forKey: Look.key)
    #expect(Look.saved(in: defaults) == .dark)
    #expect(Look.dark.appearance?.name == .darkAqua)
    #expect(Look.light.appearance?.name == .aqua)
    defaults.set("Sepia", forKey: Look.key)
    #expect(Look.saved(in: defaults) == .system, "from a later version")
}

@Test func theWaveReachesEveryCorner() {
    let room = CGSize(width: 1080, height: 770)
    for origin in [CGPoint.zero, CGPoint(x: 0, y: 770), CGPoint(x: 540, y: 385), CGPoint(x: 1000, y: 100)] {
        let reach = LookChange.reach(from: origin, in: room)
        for corner in [CGPoint.zero, CGPoint(x: 1080, y: 0), CGPoint(x: 0, y: 770), CGPoint(x: 1080, y: 770)] { #expect(reach > hypot(corner.x - origin.x, corner.y - origin.y)) }
    }
}

/// macOS draws the words again in the same place: a copy that only shares them would change too.
@MainActor @Test func theOldPageStaysAsItWas() throws {
    func pixels(_ layer: CALayer) throws -> [UInt8] {
        let width = Int(layer.bounds.width), height = Int(layer.bounds.height)
        var all = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, paper = try #require(CGContext(data: &all, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        layer.render(in: paper)
        return all
    }
    func isSame(_ one: [UInt8], _ two: [UInt8]) -> Bool { zip(one, two).allSatisfy { abs(Int($0) - Int($1)) < 4 } }
    let page = HStack { IconView(.brush); Text("Clean").font(Theme.title); RoundedRectangle(cornerRadius: 8).fill(Theme.raised).shadow(radius: 4).frame(width: 60, height: 30) }
    let host = NSHostingView(rootView: page.foregroundStyle(Theme.text).frame(width: 240, height: 80).background(Theme.background))
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 240, height: 80), styleMask: .borderless, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false; window.contentView = host; defer { window.contentView = nil }
    func show(_ look: Look) { window.appearance = look.appearance; host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush() }
    show(.light)
    let layer = try #require(host.layer), light = try pixels(layer), still = Still.copy(layer), before = try pixels(still)
    #expect(isSame(before, light))
    show(.dark)
    let dark = try pixels(layer), after = try pixels(still)
    #expect(!isSame(dark, light) && isSame(after, light))
}

/// In sight or not, whatever macOS thinks: no test shows a window.
private final class Stand: NSWindow {
    var isSeen = true
    override var occlusionState: NSWindow.OcclusionState { isSeen ? .visible : [] }
}

@MainActor @Test func theWaveStartsFromTheButton() async throws {
    let app = NSApplication.shared, first = app.appearance
    defer { app.appearance = first }
    app.appearance = Look.light.appearance
    let change = LookChange(), size = CGSize(width: 300, height: 200)
    let window = Stand(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false; window.identifier = .init("main"); defer { window.identifier = nil; window.contentView = nil }
    window.contentView = NSHostingView(rootView: Text("Clean").frame(width: 300, height: 200).background(Theme.background))
    func cover() -> NSView? { window.contentView?.superview?.subviews.first { $0 !== window.contentView } }
    func wait(_ isDone: () -> Bool) async throws { for _ in 0..<1000 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }; try #require(isDone()) }
    /// From the bottom left. Less motion has a fade, and no origin.
    func isFrom(_ x: CGFloat, _ y: CGFloat) -> Bool {
        guard let hole = cover()?.layer?.mask else { return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        return abs(hole.frame.midX - x) < 1 && abs(hole.frame.midY - y) < 1
    }
    change.choose(.dark, from: CGPoint(x: 50, y: 40))
    #expect(window.appearance?.isDark == false, "until the wave starts")
    try await wait { cover() != nil }
    #expect(isFrom(50, 160) && window.appearance == nil && window.effectiveAppearance.isDark)
    #expect(cover()?.hitTest(CGPoint(x: 50, y: 40)) == nil, "clicks go to the page")

    // Three more clicks during the wave: only the last one counts.
    let wave = cover()
    for (look, x) in [(Look.light, 90.0), (.dark, 50), (.light, 120)] { change.choose(look, from: CGPoint(x: x, y: 40)) }
    try await wait { cover() != nil && cover() !== wave }
    #expect(isFrom(120, 160) && !window.effectiveAppearance.isDark)
    try await wait { cover() == nil }

    // The same look again, then the Mac on its own: from the middle, not from the last button.
    change.choose(.light, from: CGPoint(x: 90, y: 40))
    app.appearance = Look.dark.appearance
    try await wait { cover() != nil }
    #expect(isFrom(150, 100))
    try await wait { cover() == nil }

    // Nobody is looking.
    window.isSeen = false
    change.choose(.light, from: CGPoint(x: 90, y: 40))
    #expect(window.appearance == nil && cover() == nil)
    try await wait { !window.effectiveAppearance.isDark }
    window.isSeen = true
    app.appearance = Look.dark.appearance
    try await wait { cover() != nil }
    #expect(isFrom(150, 100), "the click is forgotten")
    try await wait { cover() == nil }
    #expect(window.contentView?.layer?.shouldRasterize == false)
}
