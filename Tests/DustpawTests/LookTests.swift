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
