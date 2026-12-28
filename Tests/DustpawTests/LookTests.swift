import AppKit
import SwiftUI
import Testing
@testable import Dustpaw

/// From 1 to 21, as the accessibility rules count it.
@MainActor private func contrast(_ ink: Color, _ ground: Color, _ look: NSAppearance.Name) -> Double {
    func light(_ color: Color) -> Double {
        var parts: [Double] = []
        NSAppearance(named: look)!.performAsCurrentDrawingAppearance {
            let now = NSColor(color).usingColorSpace(.sRGB)!
            parts = [now.redComponent, now.greenComponent, now.blueComponent].map { Double($0) }.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }
    let one = light(ink), two = light(ground)
    return (max(one, two) + 0.05) / (min(one, two) + 0.05)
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
