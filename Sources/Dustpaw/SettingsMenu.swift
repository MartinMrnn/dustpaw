import SwiftUI

/// Over the window, above the button that opens it: the look, the menu bar, and the new versions of Dustpaw.
struct SettingsMenu: View {
    @Environment(Model.self) private var model
    @Environment(OwnUpdate.self) private var own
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
    /// An installation stays in sight.
    private func close() { if !own.isInstalling { model.isMenuOpen = false } }
}

struct SettingsCard: View {
    @Environment(Keeper.self) private var keeper
    @Environment(Model.self) private var model
    @Environment(OwnUpdate.self) private var own
    @AppStorage(Look.key) private var look = Look.system
    @AccessibilityFocusState private var isRead: Bool
    @State private var isHovered = false
    /// The middle of each choice, from the top left of the window.
    @State private var places: [Look: CGPoint] = [:]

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
            Button { model.isArranging = true } label: {
                HStack(spacing: 9) {
                    IconView(.layoutDashboard).foregroundStyle(Theme.secondary)
                    Text("Menu bar widgets")
                    Spacer(minLength: 0)
                    IconView(.chevronRight).foregroundStyle(Theme.secondary)
                }
                .frame(height: 32).padding(.horizontal, 4).background(isHovered ? Theme.hover : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
            }
            .buttonStyle(.plain).onHover { isHovered = $0 }.disabled(!keeper.isOn || own.isInstalling)
            if let version = own.version { OwnUpdateBand(version: version).padding(.top, 8).padding(.bottom, 5) }
        }
        .font(Theme.body)
        .padding(.horizontal, 13).padding(.top, 12).padding(.bottom, 8).frame(width: 284)
        .background { RoundedRectangle(cornerRadius: 12).fill(Theme.raised).shadow(color: Theme.shadow.opacity(0.18), radius: 14, y: 8) }
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.text.opacity(0.12), lineWidth: 0.5) }
        .onAppear { isRead = true }
    }

    private func choice(_ one: Look) -> some View {
        Button { look = one; LookChange.current?.choose(one, from: places[one]) } label: {
            VStack(spacing: 3) {
                LookPicture(look: one).padding(4)
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent, lineWidth: 2).opacity(look == one ? 1 : 0) }
                Text(one.rawValue).font(.system(size: 12, weight: .medium)).foregroundStyle(look == one ? Theme.text : Theme.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(one.rawValue).accessibilityAddTraits(look == one ? .isSelected : [])
        .onGeometryChange(for: CGPoint.self) { let frame = $0.frame(in: .global); return CGPoint(x: frame.midX, y: frame.midY) } action: { places[one] = $0 }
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

/// The version of Dustpaw, and the next one. It never changes size.
private struct OwnUpdateBand: View {
    let version: String
    @Environment(OwnUpdate.self) private var own
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var problem: String?

    var body: some View {
        HStack(spacing: 10) {
            CatFace(isLooking: own.state == .looking, found: own.next)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.label).monospacedDigit()
                caption.font(Theme.caption).foregroundStyle(Theme.secondary).lineLimit(2)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            action
        }
        .padding(.horizontal, 10).frame(height: 54)
        .background(own.next == nil ? Theme.hover : Theme.selection, in: .rect(cornerRadius: 9))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: own.state)
        .alert(problem ?? "", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {}
    }

    private var title: String {
        guard let next = own.next, own.state != .looking else { return "Dustpaw \(version)" }
        return own.isInstalling ? "Installing \(next)" : "\(next) is out"
    }
    @ViewBuilder private var caption: some View {
        if own.state == .looking { Text("Looking for a new version…") }
        else if own.isInstalling { Text(own.isBuilt ? "A few minutes, then Dustpaw opens again." : "Dustpaw will open again.") }
        else if let news = own.news { Link(own.canInstall ? "What’s new" : "See the release", destination: news).foregroundStyle(Theme.accent) }
        else if let failure = own.failure { Text(failure) }
        // The date goes on.
        else { TimelineView(.everyMinute) { _ in Text(own.newest.map { "Up to date, \(briefAgo($0.date))" } ?? "Not checked yet") } }
    }
    @ViewBuilder private var action: some View {
        if own.isInstalling { ProgressView().controlSize(.small) }
        else if own.state == .looking { EmptyView() }
        else if own.next == nil {
            Button { Task { await own.look() } } label: { IconView(.refresh).foregroundStyle(Theme.secondary).padding(.horizontal, -5) }
                .buttonStyle(ActionButtonStyle()).fixedSize().help("Check for a new version").accessibilityLabel("Check for a new version")
        } else if own.canInstall {
            Button("Update") { Task { await own.install(); problem = own.failure } }
                .buttonStyle(ActionButtonStyle(kind: .primary)).fixedSize()
                .disabled(!own.isFree).help(own.isFree ? "" : "Once what is running is done")
        }
    }
}

/// The cat opens its eyes to look around, and hops when there is something.
private struct CatFace: View {
    let isLooking: Bool, found: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hops = 0

    private struct Glance: Equatable { var x = 0.0, lid = 1.0, tilt = 0.0 }
    private static let around = [Glance(), Glance(x: -2, tilt: -4), Glance(x: -2, lid: 0.1, tilt: -4), Glance(x: -2, tilt: -4), Glance(x: 2, tilt: 4), Glance(x: 2, lid: 0.1, tilt: 4), Glance(x: 2, tilt: 4)]
    /// The drawing is 230 wide.
    private static let size = CGSize(width: 34, height: 27.2)
    private static let head = layer("<path d=\"\(CatHead.head)\"/>")
    private static let shut = layer("<path d=\"\(CatHead.eyes)\" fill=\"none\" stroke=\"#000\" stroke-width=\"15\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>")
    private static func layer(_ path: String) -> NSImage {
        let image = NSImage(data: Data("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"148 106 230 184\" width=\"\(size.width)\" height=\"\(size.height)\">\(path)</svg>".utf8)) ?? NSImage()
        image.isTemplate = true
        return image
    }

    var body: some View {
        PhaseAnimator(isLooking && !reduceMotion ? Self.around : [Glance()]) { glance in
            Image(nsImage: Self.head).foregroundStyle(Theme.bright)
                .overlay {
                    if isLooking {
                        HStack(spacing: 4.2) { ForEach(0..<2, id: \.self) { _ in Ellipse().frame(width: 5, height: 6.5).scaleEffect(y: glance.lid) } }.offset(x: glance.x - 3.8, y: 1.3)
                    } else { Image(nsImage: Self.shut) }
                }
                .rotationEffect(.degrees(glance.tilt))
        } animation: { glance in glance.lid < 1 ? .easeIn(duration: 0.08) : .easeInOut(duration: 0.24) }
        .foregroundStyle(.black)
        .keyframeAnimator(initialValue: 0.0, trigger: hops) { $0.offset(y: $1) } keyframes: { _ in
            CubicKeyframe(-7, duration: 0.16); CubicKeyframe(0, duration: 0.14); CubicKeyframe(-3, duration: 0.1); CubicKeyframe(0, duration: 0.1)
        }
        .onChange(of: found, initial: true) { if found != nil, !reduceMotion { hops += 1 } }
        .frame(width: Self.size.width, height: Self.size.height).accessibilityHidden(true)
    }
}

/// At the bottom of the menu, next to the name of the Mac.
struct SettingsButton: View {
    @Environment(Model.self) private var model
    @Environment(OwnUpdate.self) private var own
    @State private var isHovered = false

    var body: some View {
        Button { model.isMenuOpen.toggle() } label: {
            IconView(.settings).foregroundStyle(model.isMenuOpen ? Theme.text : Theme.secondary).frame(width: 32, height: 32)
                .background(model.isMenuOpen ? Theme.track : isHovered ? Theme.sideHover : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
                .overlay(alignment: .topTrailing) { if own.next != nil { Circle().fill(Theme.accent).frame(width: 7, height: 7).padding(5) } }
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }.help("Settings (⌘,)").accessibilityLabel("Settings").accessibilityValue(own.next == nil ? "" : "A new version is out")
    }
}
