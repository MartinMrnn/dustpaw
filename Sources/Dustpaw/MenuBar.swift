import SwiftUI

/// Dustpaw in the menu bar: another small app inside the first one. Nothing is read, and nothing is drawn, until the click.
@MainActor
final class MenuBarApp: NSObject, NSApplicationDelegate {
    static func run() {
        let app = NSApplication.shared, delegate = MenuBarApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    /// The results are the ones of Overview.
    private let test = SpeedTest(defaults: shared)
    /// The settings of the window: what is chosen there shows here at the next opening.
    private static var shared: UserDefaults { UserDefaults(suiteName: "local.dustpaw") ?? .standard }
    private let awake = Awake()
    private var item: NSStatusItem?
    private var panel: NSPanel?
    /// Why the Mac can sleep again. It stays until it is seen.
    private var note: NSPanel?
    private var clicks: Any?
    private var isOpening = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        // Down, as every menu.
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        self.item = item
        test.watch()
        awake.changed = { [weak self] in self?.show(stoppedBy: $0) }
        show(stoppedBy: nil)
    }

    /// The cat has its eyes open while it keeps the Mac awake.
    private func show(stoppedBy battery: Vitals.Power?) {
        let isAwake = awake.span != nil, words = isAwake ? "Dustpaw keeps your Mac awake" : "Dustpaw"
        item?.button?.image = CatHead.image(width: 19, isAwake: isAwake)
        item?.button?.toolTip = words
        item?.button?.setAccessibilityLabel(words)
        hideNote()
        guard let battery else { return }
        close()
        note = window(BatteryNote(percent: battery.percent) { [weak self] in self?.hideNote() })
        // Without the keyboard: someone may be typing.
        note?.orderFrontRegardless()
    }
    private func hideNote() {
        note?.orderOut(nil)
        note = nil
    }

    @objc private func toggle() {
        guard panel == nil else { return close() }
        guard !isOpening else { return }
        isOpening = true
        // A few milliseconds. Before the window, or a tile would come after the others.
        Task {
            let bar = Bar.load(from: Self.shared), widgets = Set(bar.widgets)
            async let devices = widgets.contains(.devices) ? Vitals.devices() : []
            var first = await Vitals.read(for: widgets, since: nil)
            first.vitals.devices = await devices
            isOpening = false
            open(bar, first)
        }
    }

    private func open(_ bar: Bar, _ first: (vitals: Vitals, counts: Vitals.Counts)) {
        test.reload()
        hideNote()
        let figures = BarFigures(vitals: first.vitals, speed: test.face), shown = bar.only(figures.vitals.canShow), height = (item?.button?.window?.screen ?? .main)?.visibleFrame.height ?? 800
        let view = LiveBar(bar: shown, room: shown.room(on: height), test: test, awake: awake, figures: figures, counts: first.counts, use: { [weak self] in self?.use($0) }, launch: { [weak self] in self?.openDustpaw() }, quit: { NSApp.terminate(nil) })
        guard let panel = window(view) else { return }
        panel.shut = { [weak self] in self?.close() }
        panel.makeKeyAndOrderFront(nil)
        item?.button?.highlight(true)
        // A click anywhere else closes it, as a menu.
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
        self.panel = panel
    }

    /// Under the cat, and never off the screen.
    private func window(_ view: some View) -> BarPanel? {
        guard let button = item?.button, let frame = button.window?.frame, let screen = (button.window?.screen ?? .main)?.visibleFrame else { return nil }
        let view = NSHostingView(rootView: view)
        let size = view.fittingSize, panel = BarPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = view
        panel.isReleasedWhenClosed = false
        (panel.isOpaque, panel.backgroundColor, panel.hasShadow) = (false, .clear, true)
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        // The choice made in Dustpaw.
        panel.appearance = Look.saved(in: Self.shared).appearance
        panel.setFrameOrigin(CGPoint(x: min(max(frame.midX - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8), y: frame.minY - size.height - 8))
        return panel
    }

    /// A test goes on: its result is there the next time.
    private func close() {
        guard let panel else { return }
        self.panel = nil
        clicks.map(NSEvent.removeMonitor)
        clicks = nil
        item?.button?.highlight(false)
        panel.orderOut(nil)
        panel.contentView = nil
    }

    /// The panel goes first: it would be in the way.
    private func use(_ widget: BarWidget) {
        close()
        if widget == .wipe { Wipe.start() } else { Wipe.turnScreenOff() }
    }

    private func openDustpaw() {
        close()
        // Dustpaw.app/Contents/Helpers/DustpawMenu.app
        let app = (0..<3).reduce(Bundle.main.bundleURL) { url, _ in url.deletingLastPathComponent() }
        NSWorkspace.shared.openApplication(at: app, configuration: .init())
    }
}

/// Without a title bar, a window refuses the keyboard unless told otherwise.
private final class BarPanel: NSPanel {
    var shut: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { shut() }
    override func resignKey() { super.resignKey(); shut() }
}

/// The head of the cat of the app's icon. macOS gives it the colour of the menu bar.
enum CatHead {
    private static let head = "M162 176 C160 160 160 146 164 131 C168 113 183 111 196 121 C208 130 218 141 226 153 C248 146 274 146 297 153 C306 139 319 124 333 114 C347 105 359 113 360 131 C361 146 361 158 360 170 C371 190 375 218 370 243 C364 272 342 284 262 284 C186 284 162 272 156 240 C152 216 155 194 162 176 Z"
    private static let eyes = "M188 219 Q205 189 224 217 M247 217 Q267 184 288 216"
    private static let open = "<ellipse cx=\"206\" cy=\"207\" rx=\"21\" ry=\"24\"/><ellipse cx=\"268\" cy=\"207\" rx=\"21\" ry=\"24\"/>"

    static func image(width: Double, isAwake: Bool = false) -> NSImage {
        let size = CGSize(width: width, height: (width * 0.8).rounded())
        func layer(_ path: String) -> NSImage? { NSImage(data: Data("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"148 106 230 184\" width=\"\(size.width)\" height=\"\(size.height)\">\(path)</svg>".utf8)) }
        let shape = layer("<path d=\"\(head)\"/>"), holes = layer(isAwake ? open : "<path d=\"\(eyes)\" fill=\"none\" stroke=\"#000\" stroke-width=\"17\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>")
        let image = NSImage(size: size, flipped: false) {
            shape?.draw(in: $0)
            holes?.draw(in: $0, from: .zero, operation: .destinationOut, fraction: 1)
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The panel, with the figures of this Mac. It reads them only while it is open, and only what its widgets show.
private struct LiveBar: View {
    let bar: Bar, room: Double, test: SpeedTest, awake: Awake
    @State var figures: BarFigures
    @State var counts: Vitals.Counts
    let use: (BarWidget) -> Void, launch: () -> Void, quit: () -> Void
    @State private var open: BarWidget?

    var body: some View {
        BarView(bar: bar, figures: now, open: $open, room: room, keep: { awake.choose($0) }, use: { $0 == .speed ? test.isRunning ? test.stop() : test.start() : use($0) }, launch: launch, quit: quit)
            .task {
                // The processor and the network need two readings to say something.
                var pause = 0.3
                while true {
                    do { try await Task.sleep(for: .seconds(pause)) } catch { return }
                    var next = await Vitals.read(for: Set(bar.widgets), since: counts)
                    // Read once: a battery takes minutes to move.
                    next.vitals.devices = figures.vitals.devices
                    (figures.vitals, counts) = next
                    if let traffic = next.vitals.traffic { figures.curve = (figures.curve + [traffic]).suffix(60) }
                    // The last disk has left.
                    if let open, !figures.hasMore(open) { self.open = nil }
                    pause = 2
                }
            }
            .task(id: open) { await read(open) }
    }
    private var now: BarFigures {
        var now = figures
        (now.speed, now.awake) = (test.face, awake.face())
        return now
    }

    /// What only the open details need.
    private func read(_ widget: BarWidget?) async {
        switch widget {
        case .memory, .processor:
            func apps() async -> (apps: [Sensors.App], date: ContinuousClock.Instant) { await Task.detached(priority: .utility) { (Sensors.read([.appMemory]).apps, .now) }.value }
            var old = await apps()
            if widget == .memory { figures.apps = old.apps }
            var pause = widget == .memory ? 2 : 0.6
            while (try? await Task.sleep(for: .seconds(pause))) != nil {
                let new = await apps()
                if widget == .memory { figures.apps = new.apps } else {
                    figures.loads = Sensors.loads(new.apps, since: old.apps, seconds: (new.date - old.date) / .seconds(1), cores: ProcessInfo.processInfo.activeProcessorCount, busy: figures.vitals.busy)
                }
                (old, pause) = (new, 2)
            }
        case .battery:
            async let capacity = Vitals.capacity()
            func look() { (figures.watts, figures.cycles) = Vitals.use() }
            look()
            figures.warmth = await Task.detached { Sensors.read([.temperature]).heat?.battery }.value
            figures.capacity = await capacity
            while (try? await Task.sleep(for: .seconds(2))) != nil { look() }
        case .network: figures.address = Vitals.network().address
        default: break
        }
    }
}

/// The widgets where `bar` says, then what always stays. The first welcome shows it too, with made-up figures.
struct BarView: View {
    var bar = Bar.standard
    let figures: BarFigures
    @Binding var open: BarWidget?
    /// How much of the widgets the screen shows at once.
    var room = Double.infinity
    /// The editor puts the widgets on top itself.
    var isBare = false
    var keep: (Awake.Span) -> Void = { _ in }, use: (BarWidget) -> Void = { _ in }, launch: () -> Void = {}, quit: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let width = 320.0

    var body: some View {
        let frames = bar.frames, isTall = bar.height > room, height = CGFloat(min(bar.height, room))
        // In place of the dial. Without it, or if it may be out of sight, over everything: the window keeps its size.
        let stage = isTall ? nil : frames[.speed]
        VStack(spacing: 12) {
            ZStack(alignment: .topLeading) {
                Group { if isTall { ScrollView { widgets(frames) } } else { widgets(frames) } }
                    .modifier(Side(isHere: open == nil || stage != nil, x: -18))
                if let open {
                    BarDetails(widget: open, figures: figures, height: Double(stage?.height ?? height)) { show(nil) }
                        .frame(width: Bar.width, height: stage?.height ?? height, alignment: .top).offset(y: stage?.minY ?? 0)
                        .id(open).transition(.opacity.combined(with: .offset(x: reduceMotion ? 0 : 18)))
                }
            }
            .frame(width: Bar.width, height: height, alignment: .topLeading).clipped()
            HStack {
                Button("Open Dustpaw", action: launch).buttonStyle(FootStyle(ink: Theme.text))
                Spacer()
                Button("Quit", action: quit).buttonStyle(FootStyle(ink: Theme.secondary)).help("Until the next login")
            }
            .padding(.horizontal, -6).padding(.vertical, -4)
        }
        .padding(14).frame(width: Self.width)
        .foregroundStyle(Theme.text)
        .background(Theme.background, in: .rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.text.opacity(0.12), lineWidth: 0.5) }
    }

    private func widgets(_ frames: [BarWidget: CGRect]) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(isBare ? [] : bar.widgets, id: \.self) { widget in
                let frame = frames[widget]!
                BarCard(widget: widget, figures: figures, isOpen: open == widget) { if widget.isTool { use(widget) } else { show(open == widget ? nil : widget) } }
                    .modifier(Side(isHere: widget != .speed || open == nil, x: -18))
                    .frame(width: frame.width, height: frame.height, alignment: .top).offset(x: frame.minX, y: frame.minY)
            }
            keepAwake.offset(y: bar.awake)
        }
        .frame(width: Bar.width, height: bar.height, alignment: .topLeading)
    }
    private func show(_ widget: BarWidget?) { withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0)) { open = widget } }

    /// One click for a time, and the same one to turn it off. Always there: nothing moves.
    private var keepAwake: some View {
        let isOn = figures.awake.span != nil, isTooLow = !isOn && figures.vitals.power?.isAlmostEmpty == true
        return HStack(spacing: 2) {
            HStack(spacing: 7) {
                IconView(.cup).foregroundStyle(isOn ? Theme.accent : Theme.secondary)
                Text(figures.awake.line).font(Theme.label).monospacedDigit().foregroundStyle(isOn ? Theme.text : Theme.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            ForEach(Awake.Span.allCases, id: \.self) { span in
                Button(span.name) { keep(span) }.buttonStyle(SpanStyle(isOn: figures.awake.span == span))
                    .help(figures.awake.span == span ? "Turn it off" : "Keep your Mac awake \(span.words). The screen still turns off, and closing the lid still puts it to sleep.")
                    .accessibilityLabel("Keep awake \(span.words)").accessibilityAddTraits(figures.awake.span == span ? .isSelected : [])
            }
        }
        .lineLimit(1).padding(.leading, 12).padding(.trailing, 7).frame(height: 40)
        .background(isOn ? Theme.selection : Theme.backdrop, in: .rect(cornerRadius: 12))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: figures.awake.span)
        .disabled(isTooLow).opacity(isTooLow ? 0.5 : 1).help(isTooLow ? "The battery is too low. Plug in your Mac first." : "")
    }
}

/// Under the cat, when the battery let the Mac sleep again. Not a notification: macOS would ask for a permission.
struct BatteryNote: View {
    let percent: Double, close: () -> Void
    var body: some View {
        Button(action: close) {
            HStack(alignment: .top, spacing: 10) {
                IconView(.batteryLow).foregroundStyle(Mood.Level.critical.fill)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Your Mac can sleep again").font(Theme.label.weight(.semibold))
                    Text("The battery is down to \(Int(percent.rounded()))%.").font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12).contentShape(.rect)
        }
        .buttonStyle(.plain).foregroundStyle(Theme.text).help("Click to close")
        .background(Theme.background, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.text.opacity(0.12), lineWidth: 0.5) }
    }
}

/// One of two pages in the same place. The window keeps its size.
struct Side: ViewModifier {
    let isHere: Bool, x: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.offset(x: isHere || reduceMotion ? 0 : x).opacity(isHere ? 1 : 0).allowsHitTesting(isHere).accessibilityHidden(!isHere)
    }
}
struct TileStyle: ButtonStyle {
    @State private var isHovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.overlay { RoundedRectangle(cornerRadius: 12).fill(Theme.text.opacity(isHovered ? 0.04 : 0)).allowsHitTesting(false) }
            .contentShape(.rect(cornerRadius: 12)).scaleEffect(configuration.isPressed ? 0.98 : 1).onHover { isHovered = $0 }
    }
}
private struct SpanStyle: ButtonStyle {
    let isOn: Bool
    @State private var isHovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Theme.label).foregroundStyle(isOn ? .white : Theme.text).frame(width: 34, height: 26)
            .background(isOn ? Theme.solid : Theme.text.opacity(isHovered ? 0.06 : 0), in: .rect(cornerRadius: 7)).contentShape(.rect).onHover { isHovered = $0 }
    }
}
private struct FootStyle: ButtonStyle {
    let ink: Color
    @State private var isHovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Theme.label).foregroundStyle(ink).padding(.horizontal, 8).frame(height: 30)
            .background(isHovered ? Theme.hover : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect).onHover { isHovered = $0 }
    }
}
