import SwiftUI

/// Design tokens: white and neutral greys, one blue accent, and colour for states only. Every text pair is at least 4.5:1.
enum Theme {
    static let background = Color.white
    /// Under the sidebar and around the white panel.
    static let backdrop = Color(hex: 0xF3F5F8)
    static let line = Color(hex: 0xE1E5EA)
    static let track = Color(hex: 0xE9EDF1)
    /// Around a white button, or a ring that is still empty.
    static let edge = Color(hex: 0xCDD4DB)
    static let text = Color(hex: 0x1F2328)
    static let secondary = Color(hex: 0x59636E)
    static let accent = Color(hex: 0x0969DA)
    /// The cat's own blue.
    static let bright = Color(hex: 0x3B8CFF)
    /// Behind the chosen line or filter.
    static let selection = Color(hex: 0xE4F0FE)
    /// Behind what removes something, under the pointer.
    static let danger = Color(hex: 0xFDEBEC)
    /// Behind what is worth a look.
    static let caution = Color(hex: 0xFFF6E5)

    /// What is still in use, next to the accent.
    static let idle = Color(hex: 0xD5DBE3)

    /// Next to the accent when a graph needs a second tone.
    static let neutral = Color(hex: 0x6E7781)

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

extension Mood.Level {
    /// Graphs and icons.
    var fill: Color {
        switch self {
        case .good: Color(hex: 0x2DA44E)
        case .warning: Color(hex: 0xE8A200)
        case .critical: Color(hex: 0xDC3C3D)
        case .busy: Theme.accent
        case .asleep: Color(hex: 0x8A94A0)
        }
    }
    /// Text.
    var ink: Color {
        switch self {
        case .good: Color(hex: 0x116329)
        case .warning: Color(hex: 0x7D4E00)
        case .critical: Color(hex: 0xB01C27)
        case .busy: Color(hex: 0x0860C7)
        case .asleep: Color(hex: 0x4B5560)
        }
    }
}

/// Blue is for actions: solid for the next step, white to step back. Red removes something.
struct ActionButtonStyle: ButtonStyle {
    enum Kind { case primary, plain, danger }
    var kind = Kind.plain
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var background: Color {
        switch kind {
        case .primary: isHovered ? Color(hex: 0x0757B5) : Theme.accent
        case .plain: isHovered ? Theme.backdrop : .white
        case .danger: isHovered ? Theme.danger : .white
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.label)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 34)
            .foregroundStyle(kind == .primary ? .white : kind == .danger ? Mood.Level.critical.ink : Theme.text)
            .background(background, in: .rect(cornerRadius: 8))
            .overlay { if kind != .primary { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.edge) } }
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
            .background { RoundedRectangle(cornerRadius: 12).fill(.white).shadow(color: Theme.text.opacity(0.06), radius: 4, y: 2) }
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
