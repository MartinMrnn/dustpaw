import SwiftUI

/// Over the window, above the button that opens it: the look, and the menu bar.
struct SettingsMenu: View {
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if model.isMenuOpen {
                Color.clear.contentShape(.rect).onTapGesture(perform: close).accessibilityHidden(true)
                    .background { Button("Close", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
                SettingsCard()
                    .accessibilityElement(children: .contain).accessibilityLabel("Settings").accessibilityAddTraits(.isModal).accessibilityAction(.escape, close)
                    .padding(.leading, 10).padding(.bottom, 52)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.94, anchor: .bottomLeading).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.28, bounce: 0.12), value: model.isMenuOpen)
    }
    private func close() { model.isMenuOpen = false }
}

struct SettingsCard: View {
    @Environment(Keeper.self) private var keeper
    @AppStorage(Look.key) private var look = Look.system
    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) { ForEach(Look.allCases, id: \.self) { one in choice(one) } }
                .accessibilityElement(children: .contain).accessibilityLabel("Appearance").accessibilityFocused($isRead)
            Rectangle().fill(Theme.line).frame(height: 1).padding(.top, 10).padding(.bottom, 5)
            HStack(spacing: 9) {
                IconView(.panelTop).foregroundStyle(Theme.secondary)
                Text("Show in menu bar")
                Spacer(minLength: 0)
                Toggle("Show in menu bar", isOn: Binding { keeper.isOn } set: { isOn in Task { await keeper.turn(on: isOn) } })
                    .toggleStyle(.switch).controlSize(.small).labelsHidden().tint(Theme.solid)
            }
            .frame(height: 32).padding(.horizontal, 4)
        }
        .font(Theme.body)
        .padding(.horizontal, 13).padding(.top, 12).padding(.bottom, 8).frame(width: 284)
        .background { RoundedRectangle(cornerRadius: 12).fill(Theme.raised).shadow(color: Theme.shadow.opacity(0.18), radius: 14, y: 8) }
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.text.opacity(0.12), lineWidth: 0.5) }
        .onAppear { isRead = true }
    }

    private func choice(_ one: Look) -> some View {
        Button { look = one } label: {
            VStack(spacing: 3) {
                LookPicture(look: one).padding(4)
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent, lineWidth: 2).opacity(look == one ? 1 : 0) }
                Text(one.rawValue).font(.system(size: 12, weight: .medium)).foregroundStyle(look == one ? Theme.text : Theme.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(one.rawValue).accessibilityAddTraits(look == one ? .isSelected : [])
    }
}

/// The window in small, in that look. Half and half for the one of the Mac.
private struct LookPicture: View {
    let look: Look

    var body: some View {
        window.environment(\.colorScheme, look == .dark ? .dark : .light)
            .overlay {
                if look == .system {
                    window.environment(\.colorScheme, .dark)
                        .mask { Path { $0.addLines([CGPoint(x: 48, y: 0), CGPoint(x: 78, y: 0), CGPoint(x: 78, y: 50), CGPoint(x: 30, y: 50)]) } }
                }
            }
            .clipShape(.rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.edge) }
    }
    private var window: some View {
        ZStack(alignment: .topLeading) {
            Theme.backdrop
            ForEach([14, 21, 28], id: \.self) { y in Capsule().fill(Theme.edge).frame(width: y == 21 ? 11 : 13, height: 3).offset(x: 5, y: CGFloat(y)) }
            UnevenRoundedRectangle(topLeadingRadius: 4).fill(Theme.background).frame(width: 54, height: 45).offset(x: 24, y: 5)
            Circle().fill(Theme.bright).frame(width: 10, height: 10).offset(x: 31, y: 12)
            Capsule().fill(Theme.edge).frame(width: 24, height: 3).offset(x: 46, y: 15.5)
            ForEach([31, 53], id: \.self) { x in RoundedRectangle(cornerRadius: 3).fill(Theme.track).frame(width: 18, height: 15).offset(x: CGFloat(x), y: 28) }
        }
        .frame(width: 78, height: 50, alignment: .topLeading)
    }
}

/// At the bottom of the menu, next to the name of the Mac.
struct SettingsButton: View {
    @Environment(Model.self) private var model
    @State private var isHovered = false

    var body: some View {
        Button { model.isMenuOpen.toggle() } label: {
            IconView(.settings).foregroundStyle(model.isMenuOpen ? Theme.text : Theme.secondary).frame(width: 32, height: 32)
                .background(model.isMenuOpen ? Theme.track : isHovered ? Theme.sideHover : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }.help("Settings (⌘,)").accessibilityLabel("Settings")
    }
}
