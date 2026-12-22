import SwiftUI

/// Design tokens: white and neutral greys, one blue accent, and colour for states only. Every text pair is at least 4.5:1.
enum Theme {
    static let background = Color.white
    static let rail = Color(hex: 0xF6F8FA)
    static let line = Color(hex: 0xE1E5EA)
    static let track = Color(hex: 0xE9EDF1)
    static let text = Color(hex: 0x1F2328)
    static let secondary = Color(hex: 0x59636E)
    static let accent = Color(hex: 0x0969DA)

    static let accentSoft = Color(hex: 0xE4F0FE)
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
    var icon: String {
        switch self {
        case .good: "checkmark.circle.fill"
        case .warning, .critical: "exclamationmark.triangle.fill"
        case .busy: "circle.dotted"
        case .asleep: "moon.fill"
        }
    }
}

/// Blue is for actions: solid for the next step, tinted for the other one, white to step back.
struct ActionButtonStyle: ButtonStyle {
    enum Kind { case primary, tinted, plain }
    var kind = Kind.plain
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var background: Color {
        switch kind {
        case .primary: isHovered ? Color(hex: 0x0757B5) : Theme.accent
        case .tinted: isHovered ? Color(hex: 0xD3E6FD) : Theme.accentSoft
        case .plain: isHovered ? Theme.rail : .white
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.label)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 34)
            .foregroundStyle(kind == .primary ? .white : kind == .tinted ? Mood.Level.busy.ink : Theme.text)
            .background(background, in: .rect(cornerRadius: 8))
            .overlay { if kind == .plain { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0xCDD4DB)) } }
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(.rect(cornerRadius: 8))
            .onHover { isHovered = $0 }
    }
}

/// A white card with a hairline border.
struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.white, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line) }
    }
}

struct IconTile: View {
    let icon: String
    var color = Theme.secondary
    var body: some View {
        Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
            .frame(width: 26, height: 26)
            .background(color == Theme.secondary ? Theme.track : color.opacity(0.12), in: .rect(cornerRadius: 7))
            .accessibilityHidden(true)
    }
}

/// State as an icon, a word and a colour, never the colour alone.
struct Chip: View {
    let text: String
    let level: Mood.Level
    let word: String
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: level.icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(level.fill)
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(level == .good ? Theme.text : level.ink)
        }
        .padding(.horizontal, 9).frame(height: 24)
        .background(.white, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(level == .good ? Theme.line : level.fill.opacity(0.45)) }
        .fixedSize()
        .help("\(text): \(word)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text).accessibilityValue(word)
    }
}

/// A faint dot grid that fades out: texture, not colour.
struct DotGrid: View {
    var body: some View {
        Canvas { context, size in
            var dots = Path()
            for x in stride(from: 7.0, to: size.width, by: 14) {
                for y in stride(from: 7.0, to: size.height, by: 14) { dots.addEllipse(in: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5)) }
            }
            context.fill(dots, with: .color(Theme.text.opacity(0.16)))
        }
        .mask(LinearGradient(colors: [.black, .black.opacity(0.25)], startPoint: .leading, endPoint: .trailing))
        .accessibilityHidden(true)
    }
}
