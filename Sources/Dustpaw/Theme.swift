import SwiftUI

/// Design tokens: white and neutral greys, one blue accent, and colour for states only. Every text pair is at least 4.5:1.
enum Theme {
    /// The panel, and the sheets.
    static let background = Color(light: 0xFFFFFF, dark: 0x1E1F21)
    /// Under the sidebar and around the panel, and behind what sits in it.
    static let backdrop = Color(light: 0xF3F5F8, dark: 0x161719)
    /// Cards and bubbles, over the panel.
    static let raised = Color(light: 0xFFFFFF, dark: 0x27292C)
    /// The chosen one of a few.
    static let chosen = Color(light: 0xFFFFFF, dark: 0x33363A)
    /// Under the pointer.
    static let hover = Color(light: 0xF3F5F8, dark: 0x2B2D31)
    static let line = Color(light: 0xE1E5EA, dark: 0x35383C)
    static let track = Color(light: 0xE9EDF1, dark: 0x3A3D42)
    /// Around a button, or a ring that is still empty.
    static let edge = Color(light: 0xCDD4DB, dark: 0x4B5057)
    static let text = Color(light: 0x1F2328, dark: 0xE9EBEE)
    static let secondary = Color(light: 0x59636E, dark: 0xA4AAB3)
    /// Words, icons and lines.
    static let accent = Color(light: 0x0969DA, dark: 0x58A6FF)
    /// The same blue where white words sit on it.
    static let solid = Color(light: 0x0969DA, dark: 0x0C71EB)
    /// The cat's own blue.
    static let bright = Color(hex: 0x3B8CFF)
    /// Behind the chosen line or filter.
    static let selection = Color(light: 0xE4F0FE, dark: 0x1C2F49)
    /// Behind what removes something, under the pointer.
    static let danger = Color(light: 0xFDEBEC, dark: 0x3D2326)
    /// Behind what is worth a look.
    static let caution = Color(light: 0xFFF6E5, dark: 0x372C17)

    /// What is still in use, next to the accent.
    static let idle = Color(light: 0xD5DBE3, dark: 0x4A4F56)

    /// Next to the accent when a graph needs a second tone.
    static let neutral = Color(hex: 0x6E7781)
    /// On the map: what the Finder shows, what it hides, and a place in there.
    static let shown = Color(light: 0xE6EFFC, dark: 0x1B2431)
    static let hidden = Color(light: 0x1F2730, dark: 0x161719)
    static let hiddenCard = Color(light: 0x303A46, dark: 0x27292C)
    static let sideHover = Color(light: 0xE9EDF1, dark: 0x222427)
    /// A shadow stays dark: a light one would glow.
    static let shadow = Color(light: 0x1F2328, dark: 0x000000)

    static let display = Font.system(size: 32, weight: .semibold)
    static let headline = Font.system(size: 24, weight: .semibold).monospacedDigit()
    static let title = Font.system(size: 15, weight: .semibold)
    static let body = Font.system(size: 13)
    static let label = Font.system(size: 13, weight: .medium)
    static let caption = Font.system(size: 12)
    static let axis = Font.system(size: 10)
    static let figure = Font.system(size: 12, weight: .medium, design: .monospaced)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension Color {
    /// Follows the look of the window it is in.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { look in
            let hex = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

extension Mood.Level {
    /// Graphs and icons.
    var fill: Color {
        switch self {
        case .good: Color(hex: 0x2DA44E)
        case .warning: Color(hex: 0xE8A200)
        case .critical: Color(hex: 0xDC3C3D)
        case .busy: Theme.solid
        case .asleep: Color(hex: 0x8A94A0)
        }
    }
    /// Text.
    var ink: Color {
        switch self {
        case .good: Color(light: 0x116329, dark: 0x5CC47A)
        case .warning: Color(light: 0x7D4E00, dark: 0xE5B454)
        case .critical: Color(light: 0xB01C27, dark: 0xFF8E89)
        case .busy: Color(light: 0x0860C7, dark: 0x7CB8FF)
        case .asleep: Color(light: 0x4B5560, dark: 0xA4AAB3)
        }
    }
}

/// Blue is for actions: solid for the next step, white to step back. Red removes something.
struct ActionButtonStyle: ButtonStyle {
    enum Kind { case primary, soft, plain, danger }
    var kind = Kind.plain
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var background: Color {
        switch kind {
        case .primary: isHovered ? Color(light: 0x0757B5, dark: 0x0A62CC) : Theme.solid
        case .soft: Theme.selection
        case .plain: isHovered ? Theme.hover : Theme.raised
        case .danger: isHovered ? Theme.danger : Theme.raised
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.label)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 34)
            .foregroundStyle(kind == .primary ? .white : kind == .soft ? Theme.accent : kind == .danger ? Mood.Level.critical.ink : Theme.text)
            .background(background, in: .rect(cornerRadius: 8))
            .overlay { if kind != .primary { RoundedRectangle(cornerRadius: 8).strokeBorder(kind == .soft ? Theme.accent.opacity(isHovered ? 0.8 : 0.35) : Theme.edge) } }
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(.rect(cornerRadius: 8))
            .onHover { isHovered = $0 }
    }
}

/// A white card, barely lifted.
struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background { RoundedRectangle(cornerRadius: 12).fill(Theme.raised).shadow(color: Theme.shadow.opacity(0.06), radius: 4, y: 2) }
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.text.opacity(0.12), lineWidth: 0.5) }
    }
}

/// Dots around the cat only, gone before any edge: texture, not colour.
struct DotHalo: View {
    /// Drawn once at its largest, then only stretched: it grows with the cat.
    let scale: Double
    private static let largest = 2.2
    var body: some View {
        dots.frame(width: 248 * Self.largest, height: 210 * Self.largest).scaleEffect(scale / Self.largest).frame(width: 248 * scale, height: 210 * scale)
    }
    private var dots: some View {
        Canvas { context, size in
            var dots = Path()
            let k = Self.largest
            for x in stride(from: 6.5, to: size.width / k, by: 13) {
                for y in stride(from: 6.5, to: size.height / k, by: 13) { dots.addEllipse(in: CGRect(x: (x - 0.8) * k, y: (y - 0.8) * k, width: 1.6 * k, height: 1.6 * k)) }
            }
            context.fill(dots, with: .color(Theme.text.opacity(0.32)))
        }
        .mask(EllipticalGradient(stops: [.init(color: .black, location: 0.25), .init(color: .black.opacity(0.66), location: 0.55), .init(color: .clear, location: 0.96)]))
        .accessibilityHidden(true)
    }
}
