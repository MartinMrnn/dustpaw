import Network
import SwiftUI

/// How this Mac is online. macOS cannot tell 4G from 5G. The name of the Wi-Fi is never read: it needs the location.
enum Connection: String {
    case wifi = "Wi-Fi", ethernet = "Ethernet", phone = "Phone hotspot", other = "Network", none = "Offline"

    /// `types`: the ones in use, the one macOS prefers first.
    init(isOnline: Bool, types: [NWInterface.InterfaceType], isExpensive: Bool) {
        let first = types.first { [.wifi, .wiredEthernet, .cellular].contains($0) }
        // What macOS calls expensive is a phone that shares its connection, over Wi-Fi or with a cable.
        self = !isOnline ? .none : isExpensive || first == .cellular ? .phone : first == .wiredEthernet ? .ethernet : first == .wifi ? .wifi : .other
    }
    var icon: Icon { self == .ethernet ? .cable : self == .phone ? .phone : self == .other ? .activity : .wifi }
}

/// Measured by networkQuality, that comes with macOS, against Apple's servers. It only runs when asked.
@MainActor @Observable
final class SpeedTest {
    /// One after the other: together, each takes from the other.
    enum Phase: String, CaseIterable {
        case download = "Download", upload = "Upload"
        /// networkQuality wants to know what to leave out.
        var option: String { self == .download ? "-u" : "-d" }
        /// On a phone, 100 MB in all.
        var most: Double { self == .download ? 70e6 : 30e6 }
        var icon: Icon { self == .download ? .arrowDown : .arrowUp }
    }
    /// `latency`: in milliseconds, before the line is busy.
    struct Speed: Codable, Equatable {
        var down = 0.0, up = 0.0, date = Date(), latency: Double?, server: String?
        func value(_ phase: Phase) -> Double { phase == .download ? down : up }
        /// "defra1-edge-bx-006.aaplimg.com": the country comes first.
        var place: String {
            let code = server?.prefix(2).uppercased() ?? ""
            let isKnown = server?.hasSuffix(".aaplimg.com") == true && Locale.Region.isoRegions.contains { $0.identifier == code }
            return isKnown ? "Apple, \(Locale(identifier: "en_US").localizedString(forRegionCode: code) ?? code)" : "Apple"
        }
    }
    /// networkQuality stops by itself after 8 seconds each way. This is for the one of an older macOS, that has no limit.
    private let seconds: Double

    private(set) var connection = Connection.none
    private(set) var hasFailed = false
    private(set) var phase: Phase?
    /// The figures on screen come from a test that has just ended.
    private(set) var isNew = false
    private var now: Speed?
    /// The last one of each connection: a cable never shows the speed of the Wi-Fi.
    private var results: [String: Speed]
    private var work: Task<Void, Never>?
    private let defaults: UserDefaults
    private let program: String
    @ObservationIgnored private var monitor: NWPathMonitor?

    var isRunning: Bool { phase != nil }
    var shown: Speed? { now ?? results[connection.rawValue] }

    /// What the menu bar shows of it.
    struct Face { var connection = Connection.wifi, speed: Speed?, phase: Phase?, note = "" }
    var face: Face { Face(connection: connection, speed: shown, phase: phase, note: note) }
    /// When it was, or why there is nothing yet.
    var note: String {
        if hasFailed { return "it did not work" }
        if let phase { return phase == .download ? "1 of 2" : "2 of 2" }
        if isNew { return "just now" }
        if connection == .phone { return "uses up to 100 MB" }
        return shown.map { dayName($0.date) } ?? (connection == .none ? "offline" : "not tested yet")
    }

    init(defaults: UserDefaults = .standard, program: String = "/usr/bin/networkQuality", seconds: Double = 15) {
        (self.defaults, self.program, self.seconds) = (defaults, program, seconds)
        results = [:]
        reload()
    }
    /// Overview and the menu bar are two programs with the same results.
    func reload() {
        results = defaults.data(forKey: "speed").flatMap { try? JSONDecoder().decode([String: Speed].self, from: $0) } ?? [:]
    }

    /// Follows the connection. Nothing is sent.
    func watch() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            let new = Connection(isOnline: path.status == .satisfied, types: path.availableInterfaces.map(\.type), isExpensive: path.isExpensive)
            Task { @MainActor [weak self] in self?.take(new) }
        }
        monitor.start(queue: .main)
        self.monitor = monitor
    }
    func take(_ new: Connection) {
        guard new != connection else { return }
        // Half of a test on each would be the speed of neither.
        stop()
        connection = new
        (isNew, hasFailed) = (false, false)
    }

    func start() {
        guard !isRunning, connection != .none else { return }
        (now, phase, isNew, hasFailed) = (Speed(), .download, false, false)
        work = Task {
            for phase in Phase.allCases {
                self.phase = phase
                if await !measure(phase, ["-M", "8"]) { _ = await measure(phase, []) }
                guard !Task.isCancelled else { return }
                if now?.down == 0 { break }
            }
            if var speed = now, speed.down > 0, speed.up > 0 {
                speed.date = Date()
                reload()
                results[connection.rawValue] = speed
                defaults.set(try? JSONEncoder().encode(results), forKey: "speed")
                isNew = true
            } else {
                hasFailed = true
            }
            (now, phase) = (nil, nil)
        }
    }
    /// false when the tool of this macOS does not know the limit.
    private func measure(_ phase: Phase, _ limit: [String]) async -> Bool {
        let start = ContinuousClock.now
        do {
            // It only speaks live to a terminal: `script` gives it one, and each line replaces the last.
            for try await line in Mole.lines(["-q", "/dev/null", program, phase.option, "-v"] + limit, executable: "/usr/bin/script", endings: [0x0A, 0x0D]) {
                guard !Task.isCancelled else { return true }
                if line.contains("invalid option") { return false }
                let said = Self.read(line), figure = phase == .download ? said.down : said.up
                if let figure { if phase == .download { now?.down = figure } else { now?.up = figure } }
                // The first one, before the line was busy.
                if now?.latency == nil { now?.latency = said.latency }
                if now?.server == nil { now?.server = said.server }
                if figure ?? 0 > 0, ContinuousClock.now - start > .seconds(seconds) || connection == .phone && said.bytes >= phase.most { break }
            }
        } catch {}
        return true
    }
    func stop() {
        work?.cancel()
        (now, phase) = (nil, nil)
    }

    struct Said: Equatable { var down: Double?, up: Double?, bytes = 0.0, latency: Double?, server: String? }
    /// Both figures while it runs, one per line at the end. In megabits per second.
    nonisolated static func read(_ line: String) -> Said {
        var said = Said()
        for match in line.matches(of: /(Down|Up)(?:link|load)(?: capacity)?:(?: capacity)? ([\d.]+) ([KMG]?)bps/) {
            let speed = (Double(match.2) ?? 0) * (match.3 == "G" ? 1000 : match.3 == "K" ? 0.001 : match.3 == "" ? 0.000001 : 1)
            if match.1 == "Down" { said.down = speed } else { said.up = speed }
        }
        for match in line.matches(of: /\(([\d.]+) ([KMG]?)B,/) { said.bytes += (Double(match.1) ?? 0) * (match.2 == "G" ? 1e9 : match.2 == "M" ? 1e6 : match.2 == "K" ? 1000 : 1) }
        said.latency = line.firstMatch(of: /Idle Latency: ([\d.]+) milli/).flatMap { Double($0.1) }
        said.server = line.firstMatch(of: /Test Endpoint: (\S+)/).map { String($0.1) }
        return said
    }
}

/// What a connection is good for, from the easiest to the hardest.
enum Tier: String, CaseIterable {
    case calls = "Video calls", tv = "4K streaming", gaming = "Gaming", live = "Going live", cloud = "Cloud gaming", models = "Local AI"

    /// In Mbps and milliseconds, from the makers when they say it.
    var needs: (down: Double, up: Double, latency: Double) {
        switch self {
        case .calls: (4, 4, 150)
        case .tv: (15, 0, .infinity)
        case .gaming: (25, 0, 50)
        case .live: (0, 8, .infinity)
        case .cloud: (45, 0, 50)
        case .models: (200, 0, .infinity)
        }
    }
    var why: String {
        switch self {
        case .calls: "Zoom in 1080p: 4 Mbps each way."
        case .tv: "Netflix in 4K: 15 Mbps."
        case .gaming: "Online, on a console or a computer: 25 Mbps, and an answer in 50 ms."
        case .live: "Twitch in 1080p, 60 frames per second: 8 Mbps of upload."
        case .cloud: "GeForce NOW in 4K: 45 Mbps, and an answer in 50 ms."
        case .models: "A 14 GB model downloaded in 10 minutes: 200 Mbps."
        }
    }
    var icon: Icon { switch self { case .calls: .call; case .tv: .tv; case .gaming: .gamepad; case .live: .broadcast; case .cloud: .cloud; case .models: .cpu } }

    /// What it would take. nil when it is there. A latency nobody measured is not held against it.
    func missing(_ speed: SpeedTest.Speed) -> String? {
        speed.down < needs.down ? "↓ \(Int(needs.down))" : speed.up < needs.up ? "↑ \(Int(needs.up))" : (speed.latency ?? 0) > needs.latency ? "\(Int(needs.latency)) ms" : nil
    }
}

/// Both ways, the latency and the server, then what it is good for.
struct SpeedResult: View {
    let speed: SpeedTest.Speed
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) { ForEach(SpeedTest.Phase.allCases, id: \.self) { way in
                let value = speed.value(way)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) { IconView(way.icon); Text(way.rawValue).font(Theme.caption) }.foregroundStyle(Theme.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) { Text(megabits(value)).font(Theme.headline); Text("Mbps").font(Theme.caption).foregroundStyle(Theme.secondary) }
                    PartsBar(parts: [(Dial.share(value), Mark.speed(value, way).fill)], total: 1, height: 5).padding(.top, 5).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            } }
            HStack {
                if let latency = speed.latency { Text("\(Int(latency.rounded())) ms of latency").monospacedDigit() }
                Spacer()
                Text(speed.place).help(speed.server ?? "")
            }
            .font(Theme.caption).foregroundStyle(Theme.secondary).lineLimit(1).padding(.top, 10)
            Grid(horizontalSpacing: 12, verticalSpacing: 0) { ForEach(0..<3, id: \.self) { row in
                GridRow { TierRow(tier: Tier.allCases[row], speed: speed); TierRow(tier: Tier.allCases[row + 3], speed: speed) }
            } }
            .padding(.top, 10)
        }
        .padding(.top, 10)
    }
}

struct TierRow: View {
    let tier: Tier, speed: SpeedTest.Speed
    var body: some View {
        let missing = tier.missing(speed)
        HStack(spacing: 0) {
            IconView(tier.icon).foregroundStyle(missing == nil ? Theme.text : Theme.edge).padding(.trailing, 6)
            Text(tier.rawValue).font(Theme.caption).foregroundStyle(missing == nil ? Theme.text : Theme.secondary)
            Spacer(minLength: 4)
            if let missing {
                Text(missing).font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.secondary)
            } else {
                IconView(.check).foregroundStyle(Mood.Level.good.fill)
            }
        }
        // Lower in the smallest window: the card never grows.
        .lineLimit(1).frame(minHeight: 16, maxHeight: 22).contentShape(.rect).help(tier.why)
        .accessibilityElement(children: .ignore).accessibilityLabel(tier.rawValue).accessibilityValue(missing == nil ? "Yes" : "No. \(tier.why)")
    }
}

/// A speedometer without a needle: its lines light up one after the other. Ten times faster is one third more.
struct Dial: View {
    let speed: Double
    var way = SpeedTest.Phase.download
    /// In a small card, the lines are side by side.
    var isFlat = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    nonisolated static func share(_ speed: Double) -> Double { min(1, log10(1 + speed) / 3) }

    var body: some View {
        // The more, the better: it goes from red to green on the way up.
        let color = Mark.speed(speed, way).fill
        return GeometryReader { geo in
            let stroke = StrokeStyle(lineWidth: isFlat ? 2 : Lines.radius(geo.size) / 30, lineCap: .round)
            Lines(share: 1, length: 0.12, isFlat: isFlat).stroke(Theme.line, style: stroke)
            Lines(share: Self.share(speed), length: 0.17, isFlat: isFlat).stroke(color, style: stroke)
        }
        // Until the next figure, about five times per second.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: speed)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: color)
        .accessibilityHidden(true)
    }

    private struct Lines: Shape {
        var share: Double
        let length: Double, isFlat: Bool
        var animatableData: Double { get { share } set { share = newValue } }
        static func radius(_ size: CGSize) -> Double { min(Double(size.width) / 2, Double(size.height) / 1.37) - 3 }

        func path(in rect: CGRect) -> Path {
            let radius = Self.radius(rect.size), middle = CGPoint(x: rect.midX, y: rect.minY + radius + 3)
            return Path { path in
                for i in 0...40 {
                    // The next one grows from the edge.
                    let part = min(1, share * 41 - Double(i))
                    guard part > 0 else { break }
                    if isFlat {
                        let x = 1 + (Double(rect.width) - 2) * Double(i) / 40, half = (Double(rect.height) / 2 - 1) * length / 0.17 * part
                        path.move(to: CGPoint(x: x, y: Double(rect.midY) - half))
                        path.addLine(to: CGPoint(x: x, y: Double(rect.midY) + half))
                        continue
                    }
                    let angle = Double.pi * (0.88 + 1.24 * Double(i) / 40), inner = radius * (1 - length * part)
                    path.move(to: CGPoint(x: middle.x + cos(angle) * radius, y: middle.y + sin(angle) * radius))
                    path.addLine(to: CGPoint(x: middle.x + cos(angle) * inner, y: middle.y + sin(angle) * inner))
                }
            }
        }
    }
}
