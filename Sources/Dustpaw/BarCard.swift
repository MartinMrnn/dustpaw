import SwiftUI

/// What the panel says of a Mac. The second part is only read for the details that are open.
struct BarFigures {
    var vitals: Vitals, speed: SpeedTest.Face, awake = Awake.Face()
    /// Since the panel is open.
    var curve: [Vitals.Traffic] = []
    var apps: [Sensors.App] = [], loads: [(app: Sensors.App, percent: Double)] = []
    var watts: Double?, cycles: Int?, capacity: Double?, warmth: Double?
    var address: String?

    /// There is something behind the widget. Its arrow shows only then.
    func hasMore(_ widget: BarWidget) -> Bool {
        switch widget {
        case .memory, .processor, .battery, .network: true
        case .storage: !vitals.disks.isEmpty
        case .devices: vitals.devices.count > 1
        case .speed, .wipe, .screenOff: false
        }
    }
}

extension Vitals {
    /// Without a battery, or with nothing connected, the others take the place.
    func canShow(_ widget: BarWidget) -> Bool { widget == .battery ? power != nil : widget == .devices ? !devices.isEmpty : true }
}

extension BarWidget {
    var icon: Icon {
        switch self {
        case .storage: .hardDrive
        case .memory: .memoryStick
        case .processor: .cpu
        case .battery: .batteryMedium
        case .network: .arrowDownUp
        case .devices: .mouse
        case .speed: .gaugeCard
        case .wipe: .wipe
        case .screenOff: .moon
        }
    }
}

extension Vitals.Device {
    /// In the words of macOS.
    var icon: Icon { switch kind { case "Headphones", "Headset": .headphones; case "Keyboard": .keyboard; case "Mouse", "Trackpad", "AppleTrackpad": .mouse; case "Gamepad": .gamepad; default: .bluetooth } }
    var level: Mood.Level? { Mark.battery(percent, isPlugged: false) }
}

extension Vitals.Traffic {
    /// How much of the connection it takes, one way or the other. Without a test, as if it had 100 Mbps.
    func share(of speed: SpeedTest.Speed?) -> Double {
        func part(_ bytes: Double, _ most: Double?) -> Double { bytes * 8 / 1_000_000 / max(1, most.flatMap { $0 > 0 ? $0 : nil } ?? 100) }
        return min(1, max(part(down, speed?.down), part(up, speed?.up)))
    }
}

/// One widget of the panel. The panel and its editor say where, and how big.
struct BarCard: View {
    let widget: BarWidget, figures: BarFigures
    var isOpen = false, isHeld = false
    var act: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch widget.shape {
        case .dial: speedTest
        case .tile:
            if figures.hasMore(widget) { Button(action: act) { tile }.buttonStyle(TileStyle()).help(isOpen ? "Back" : hint) } else { tile }
        case .button:
            Button(action: act) {
                HStack(spacing: 7) { IconView(widget.icon).foregroundStyle(Theme.secondary); Text(widget.name).font(Theme.label); Spacer(minLength: 0) }
                    .lineLimit(1).padding(.horizontal, 12).frame(height: Bar.button).background(isHeld ? Theme.raised : Theme.backdrop, in: .rect(cornerRadius: 12))
            }
            .buttonStyle(TileStyle()).help(widget.words)
        }
    }
    private var hint: String {
        switch widget {
        case .storage: "See the other disks"
        case .memory, .processor: "See which apps use it"
        case .battery: "See its health"
        case .network: "See the curve"
        default: "See them all"
        }
    }

    // MARK: tiles

    private var tile: some View {
        let vitals = figures.vitals
        return Group {
            switch widget {
            case .storage:
                let full = (vitals.disk - vitals.free) / max(1, vitals.disk)
                tile(.hardDrive, bytes(vitals.free), "free of \(bytes(vitals.disk))", full, Mark.disk(full * 100, free: vitals.free), Theme.neutral)
            case .memory: tile(.memoryStick, bytes(vitals.used, .memory), "used of \(bytes(vitals.memory, .memory))", vitals.used / max(1, vitals.memory), vitals.pressure)
            case .processor:
                let busy = vitals.busy.map { "\(Int($0.rounded()))%" }
                // A Mac whose sensors say nothing still has a load.
                if let heat = vitals.heat { tile(.thermometer, celsius(heat), busy.map { $0 + " busy" } ?? " ", heat / 110, Mark.heat(heat)) } else { tile(.cpu, busy ?? " ", "busy", (vitals.busy ?? 0) / 100) }
            case .battery:
                if let power = vitals.power { tile(power.isPlugged ? .batteryCharging : .batteryMedium, "\(Int(power.percent.rounded()))%", power.line, power.percent / 100, Mark.battery(power.percent, isPlugged: power.isPlugged)) }
            case .network:
                let traffic = vitals.traffic
                tile(.arrowDownUp, traffic.map { perSecond($0.down / 1_000_000) } ?? "–", traffic.map { perSecond($0.up / 1_000_000) + " sent" } ?? " ", traffic?.share(of: figures.speed.speed) ?? 0)
            case .devices:
                let first = vitals.devices.first, more = vitals.devices.count - 1
                tile(first?.icon ?? .mouse, first.map { "\(Int($0.percent))%" } ?? "–", first.map { more > 0 ? "\($0.kind), \(more) more" : $0.kind } ?? "None connected", (first?.percent ?? 0) / 100, first?.level)
            case .speed, .wipe, .screenOff: EmptyView()
            }
        }
    }
    private func tile(_ icon: Icon, _ value: String, _ line: String, _ share: Double, _ level: Mood.Level? = nil, _ calm: Color = Theme.solid) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                IconView(icon).foregroundStyle(level?.fill ?? Theme.secondary)
                Text(widget.name).font(Theme.label)
                if figures.hasMore(widget) { Spacer(minLength: 0); IconView(.chevronRight).scaleEffect(x: isOpen ? -1 : 1) }
            }
            .foregroundStyle(Theme.secondary).frame(height: 20)
            Text(value).font(.system(size: 18, weight: .semibold)).monospacedDigit()
            Text(line).font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit()
            PartsBar(parts: share > 0 ? [(share, level?.fill ?? calm)] : [], total: 1, height: 8, track: BarCard.track).padding(.top, 7).accessibilityHidden(true)
        }
        .lineLimit(1).minimumScaleFactor(0.85)
        .padding(.horizontal, 12).padding(.top, 9).padding(.bottom, 12).frame(maxWidth: .infinity, alignment: .leading)
        .background(isOpen ? Theme.selection : isHeld ? Theme.raised : Theme.backdrop, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine).accessibilityValue(level == nil ? "" : "Needs attention")
    }
    static let track = Color(light: 0xDDE3EA, dark: 0x3A3D42)

    // MARK: the speed test

    /// The dial while it runs, then what it found. The button stays where it is.
    private var speedTest: some View {
        let speed = figures.speed
        return VStack(spacing: 0) {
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
            Button(speed.phase == nil ? "Test" : "Stop", action: act).buttonStyle(ActionButtonStyle(kind: .primary)).frame(width: 96).disabled(speed.connection == .none)
                .help(speed.connection == .phone ? "Uses up to 100 MB" : "Download for 8 seconds, then upload")
        }
    }

    private var dial: some View {
        let speed = figures.speed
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
}
