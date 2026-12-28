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
    private let test = SpeedTest(defaults: UserDefaults(suiteName: "local.dustpaw") ?? .standard)
    private var item: NSStatusItem?
    private var panel: NSPanel?
    private var clicks: Any?
    private var isOpening = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = CatHead.image(width: 19)
        item.button?.toolTip = "Dustpaw"
        item.button?.setAccessibilityLabel("Dustpaw")
        item.button?.target = self
        item.button?.action = #selector(toggle)
        // Down, as every menu.
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        self.item = item
        test.watch()
    }

    @objc private func toggle() {
        guard panel == nil else { return close() }
        guard !isOpening else { return }
        isOpening = true
        // A few milliseconds. Before the window, or a tile would come after the others.
        Task {
            let first = await Vitals.read(since: nil)
            isOpening = false
            open(first)
        }
    }

    private func open(_ first: (vitals: Vitals, ticks: Vitals.Ticks?)) {
        guard let button = item?.button, let frame = button.window?.frame, let screen = (button.window?.screen ?? .main)?.visibleFrame else { return }
        test.reload()
        let view = NSHostingView(rootView: LiveBar(test: test, vitals: first.vitals, ticks: first.ticks, open: { [weak self] in self?.openDustpaw() }, quit: { NSApp.terminate(nil) }))
        let size = view.fittingSize, panel = BarPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = view
        panel.isReleasedWhenClosed = false
        (panel.isOpaque, panel.backgroundColor, panel.hasShadow) = (false, .clear, true)
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        // The choice made in Dustpaw.
        panel.appearance = Look.saved(in: UserDefaults(suiteName: "local.dustpaw") ?? .standard).appearance
        panel.setFrameOrigin(CGPoint(x: min(max(frame.midX - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8), y: frame.minY - size.height - 6))
        panel.shut = { [weak self] in self?.close() }
        panel.makeKeyAndOrderFront(nil)
        button.highlight(true)
        // A click anywhere else closes it, as a menu.
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
        self.panel = panel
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

    static func image(width: Double) -> NSImage {
        let size = CGSize(width: width, height: (width * 0.8).rounded())
        func layer(_ path: String) -> NSImage? { NSImage(data: Data("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"148 106 230 184\" width=\"\(size.width)\" height=\"\(size.height)\">\(path)</svg>".utf8)) }
        let shape = layer("<path d=\"\(head)\"/>"), holes = layer("<path d=\"\(eyes)\" fill=\"none\" stroke=\"#000\" stroke-width=\"17\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>")
        let image = NSImage(size: size, flipped: false) {
            shape?.draw(in: $0)
            holes?.draw(in: $0, from: .zero, operation: .destinationOut, fraction: 1)
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The panel, with the figures of this Mac. It reads them only while it is open.
private struct LiveBar: View {
    let test: SpeedTest
    @State var vitals: Vitals
    @State var ticks: Vitals.Ticks?
    let open: () -> Void, quit: () -> Void
    @State private var apps: [Sensors.App] = []
    @State private var isMemory = false

    var body: some View {
        BarView(vitals: vitals, speed: test.face, apps: apps, isMemory: $isMemory, test: { test.isRunning ? test.stop() : test.start() }, open: open, quit: quit)
            .task {
                // The processor needs two readings to say something.
                var pause = 0.3
                while true {
                    do { try await Task.sleep(for: .seconds(pause)) } catch { return }
                    (vitals, ticks) = await Vitals.read(since: ticks)
                    pause = 2
                }
            }
            .task(id: isMemory) {
                while isMemory, !Task.isCancelled {
                    apps = await Task.detached(priority: .utility) { Sensors.read([.appMemory]).apps }.value
                    try? await Task.sleep(for: .seconds(2))
                }
            }
    }
}

/// The dial, then what matters. The first welcome shows it too, with made-up figures.
struct BarView: View {
    let vitals: Vitals, speed: SpeedTest.Face, apps: [Sensors.App]
    @Binding var isMemory: Bool
    var test: () -> Void = {}, open: () -> Void = {}, quit: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let width = 320.0

    var body: some View {
        VStack(spacing: 12) {
            ZStack(alignment: .topLeading) {
                speedTest.modifier(Side(isHere: !isMemory, x: -18))
                byApp.modifier(Side(isHere: isMemory, x: 18))
            }
            .frame(height: 234, alignment: .top).clipped()
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    let full = (vitals.disk - vitals.free) / max(1, vitals.disk)
                    tile(.hardDrive, "Storage", bytes(vitals.free), "free of \(bytes(vitals.disk))", full, Mark.disk(full * 100, free: vitals.free), Theme.neutral)
                    Button { withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0)) { isMemory.toggle() } } label: {
                        tile(.memoryStick, "Memory", bytes(vitals.used, .memory), "used of \(bytes(vitals.memory, .memory))", vitals.used / vitals.memory, vitals.pressure, isOpen: isMemory)
                    }
                    .buttonStyle(TileStyle()).help(isMemory ? "Back to the speed test" : "See which apps use it")
                }
                HStack(spacing: 10) {
                    let busy = vitals.busy.map { "\(Int($0.rounded()))%" }
                    // A Mac whose sensors say nothing still has a load.
                    if let heat = vitals.heat { tile(.thermometer, "Processor", celsius(heat), busy.map { $0 + " busy" } ?? " ", heat / 110, Mark.heat(heat)) } else { tile(.cpu, "Processor", busy ?? " ", "busy", (vitals.busy ?? 0) / 100) }
                    if let power = vitals.power { tile(power.isPlugged ? .batteryCharging : .batteryMedium, "Battery", "\(Int(power.percent.rounded()))%", power.line, power.percent / 100, Mark.battery(power.percent, isPlugged: power.isPlugged)) }
                }
            }
            HStack {
                Button("Open Dustpaw", action: open).buttonStyle(FootStyle(ink: Theme.text))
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

    /// The dial while it runs, then what it found. The button stays where it is.
    private var speedTest: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                IconView(speed.connection.icon)
                Text(speed.connection.rawValue).font(Theme.label)
                Spacer()
                // Said once.
                Text(speed.connection == .none ? "" : speed.note).font(Theme.caption).monospacedDigit().contentTransition(.opacity)
            }
            .foregroundStyle(Theme.secondary).frame(height: 20)
            let found = speed.phase == nil ? speed.speed : nil
            ZStack(alignment: .top) {
                dial.opacity(found == nil ? 1 : 0).accessibilityHidden(found != nil)
                if let found { SpeedResult(speed: found).transition(.opacity.combined(with: .offset(y: reduceMotion ? 0 : 8))) }
            }
            .frame(height: 178, alignment: .top)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: found == nil)
            Button(speed.phase == nil ? "Test" : "Stop", action: test).buttonStyle(ActionButtonStyle(kind: .primary)).frame(width: 96).disabled(speed.connection == .none)
                .help(speed.connection == .phone ? "Uses up to 100 MB" : "Download for 8 seconds, then upload")
        }
    }

    private var dial: some View {
        let way = speed.phase ?? .download, value = speed.speed?.value(way)
        return Dial(speed: value ?? 0, way: way).frame(width: 260, height: 156).padding(.top, 8)
            .overlay {
                VStack(spacing: 3) {
                    Text(value.map(megabits) ?? "–").font(.system(size: 38, weight: .semibold)).monospacedDigit().tracking(-0.8).foregroundStyle(value == nil ? Theme.edge : Theme.text)
                    Text("Mbps").font(Theme.caption).foregroundStyle(Theme.secondary)
                    if speed.phase != nil { HStack(spacing: 4) { IconView(way.icon); Text(way.rawValue).font(Theme.label) }.padding(.top, 4) }
                }
                .accessibilityElement(children: .combine).offset(y: 18)
            }
    }

    private var byApp: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0)) { isMemory = false } } label: {
                HStack(spacing: 7) { IconView(.chevronRight).scaleEffect(x: -1).foregroundStyle(Theme.secondary); Text("Memory by app").font(Theme.label.weight(.semibold)) }.contentShape(.rect)
            }
            .buttonStyle(.plain).frame(height: 20).padding(.bottom, 8)
            if apps.isEmpty { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel("Loading") }
            ForEach(apps.prefix(5), id: \.name) { app in
                HStack(spacing: 9) {
                    AppMark(app: app, size: 26)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.name).font(Theme.label).lineLimit(1).truncationMode(.middle)
                        PartsBar(parts: [(app.bytes, Theme.solid)], total: apps[0].bytes, height: 5)
                    }
                    Text(bytes(app.bytes, .memory)).font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit().frame(width: 62, alignment: .trailing)
                }
                .frame(height: 38).accessibilityElement(children: .combine)
            }
        }
    }

    private func tile(_ icon: Icon, _ name: String, _ value: String, _ line: String, _ share: Double, _ level: Mood.Level? = nil, _ calm: Color = Theme.solid, isOpen: Bool? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                IconView(icon).foregroundStyle(level?.fill ?? Theme.secondary)
                Text(name).font(Theme.label)
                if let isOpen { Spacer(minLength: 0); IconView(.chevronRight).scaleEffect(x: isOpen ? -1 : 1) }
            }
            .foregroundStyle(Theme.secondary).frame(height: 20)
            Text(value).font(.system(size: 18, weight: .semibold)).monospacedDigit()
            Text(line).font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit()
            PartsBar(parts: [(share, level?.fill ?? calm)], total: 1, height: 8, track: Color(light: 0xDDE3EA, dark: 0x3A3D42)).padding(.top, 7).accessibilityHidden(true)
        }
        .lineLimit(1).minimumScaleFactor(0.85)
        .padding(.horizontal, 12).padding(.top, 9).padding(.bottom, 12).frame(maxWidth: .infinity, alignment: .leading)
        .background(isOpen == true ? Theme.selection : Theme.backdrop, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine).accessibilityValue(level == nil ? "" : "Needs attention")
    }
}

/// One of the two pages on top. The window keeps its size.
private struct Side: ViewModifier {
    let isHere: Bool, x: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.offset(x: isHere || reduceMotion ? 0 : x).opacity(isHere ? 1 : 0).allowsHitTesting(isHere).accessibilityHidden(!isHere)
    }
}
private struct TileStyle: ButtonStyle {
    @State private var isHovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.overlay { RoundedRectangle(cornerRadius: 12).fill(Theme.text.opacity(isHovered ? 0.04 : 0)).allowsHitTesting(false) }
            .contentShape(.rect(cornerRadius: 12)).scaleEffect(configuration.isPressed ? 0.98 : 1).onHover { isHovered = $0 }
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
