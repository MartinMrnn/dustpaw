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
    struct Speed: Codable, Equatable { var down = 0.0, up = 0.0, date = Date() }
    /// A test takes 8 seconds: the figure hardly moves after 3. On a phone, 100 MB at most.
    static let most = 100e6
    private let seconds: Double

    private(set) var connection = Connection.none
    private(set) var hasFailed = false
    /// The figures on screen come from a test that has just ended.
    private(set) var isNew = false
    private var now: Speed?
    /// The last one of each connection: a cable never shows the speed of the Wi-Fi.
    private var results: [String: Speed]
    private var work: Task<Void, Never>?
    private let defaults: UserDefaults
    private let program: String
    @ObservationIgnored private var monitor: NWPathMonitor?

    var isRunning: Bool { now != nil }
    var shown: Speed? { now ?? results[connection.rawValue] }

    /// What the menu bar shows of it.
    struct Face { var connection = Connection.wifi, down: Double?, up: Double?, note = "", isRunning = false }
    var face: Face { Face(connection: connection, down: shown?.down, up: shown?.up, note: note, isRunning: isRunning) }
    /// When it was, or why there is nothing yet.
    var note: String {
        if hasFailed { return "it did not work" }
        if isRunning { return "testing" }
        if isNew { return "just now" }
        if connection == .phone { return "uses up to 100 MB" }
        return shown.map { dayName($0.date) } ?? (connection == .none ? "offline" : "not tested yet")
    }

    init(defaults: UserDefaults = .standard, program: String = "/usr/bin/networkQuality", seconds: Double = 8) {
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
        (now, isNew, hasFailed) = (Speed(), false, false)
        work = Task {
            let start = ContinuousClock.now
            do {
                // It only speaks live to a terminal: `script` gives it one, and each line replaces the last.
                for try await line in Mole.lines(["-q", "/dev/null", program, "-v"], executable: "/usr/bin/script", endings: [0x0A, 0x0D]) {
                    guard !Task.isCancelled else { return }
                    let said = Self.read(line)
                    if let down = said.down { now?.down = down }
                    if let up = said.up { now?.up = up }
                    if said.down ?? 0 > 0, ContinuousClock.now - start > .seconds(seconds) || connection == .phone && said.bytes >= Self.most { break }
                }
            } catch {}
            guard !Task.isCancelled else { return }
            if var speed = now, speed.down > 0 {
                speed.date = Date()
                reload()
                results[connection.rawValue] = speed
                defaults.set(try? JSONEncoder().encode(results), forKey: "speed")
                isNew = true
            } else {
                hasFailed = true
            }
            now = nil
        }
    }
    func stop() {
        work?.cancel()
        now = nil
    }

    struct Said: Equatable { var down: Double?, up: Double?, bytes = 0.0 }
    /// Both figures while it runs, one per line at the end. In megabits per second.
    nonisolated static func read(_ line: String) -> Said {
        var said = Said()
        for match in line.matches(of: /(Down|Up)(?:link|load)(?: capacity)?:(?: capacity)? ([\d.]+) ([KMG]?)bps/) {
            let speed = (Double(match.2) ?? 0) * (match.3 == "G" ? 1000 : match.3 == "K" ? 0.001 : match.3 == "" ? 0.000001 : 1)
            if match.1 == "Down" { said.down = speed } else { said.up = speed }
        }
        for match in line.matches(of: /\(([\d.]+) ([KMG]?)B,/) { said.bytes += (Double(match.1) ?? 0) * (match.2 == "G" ? 1e9 : match.2 == "M" ? 1e6 : match.2 == "K" ? 1000 : 1) }
        return said
    }
}

/// A speedometer without a needle: its lines light up one after the other. Ten times faster is one third more.
struct Dial: View {
    let speed: Double
    /// In a small card, the lines are side by side.
    var isFlat = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    nonisolated static func share(_ speed: Double) -> Double { min(1, log10(1 + speed) / 3) }

    var body: some View {
        // The more, the better: it goes from red to green on the way up.
        let color = Mark.speed(speed).fill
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
