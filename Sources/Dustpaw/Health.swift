import Foundation

/// What takes points away from the health score, and what to do about it.
struct Loss: Equatable, Sendable {
    let name: String, value: String, advice: String
    /// Past the mark where Mole takes away the most, or only on the way there.
    var level = Mood.Level.warning
    /// Nil when Mole counts another way than we know.
    var points: Int?
}

extension Snapshot {
    static let uptimeNote = "Sleep and an empty battery don’t count as a restart."

    /// The sums of Mole, that only gives the total: `cmd/status/metrics_health.go`, in version 1.77.
    var losses: [Loss] {
        var found: [(loss: Loss, points: Double)] = []
        func add(_ name: String, _ value: String, _ advice: String, _ points: Double, isHigh: Bool = false) {
            if points > 0 { found.append((Loss(name: name, value: value, advice: advice, level: isHigh ? .critical : .warning), points)) }
        }
        /// Nothing up to `calm`, half of the weight at `high`, then all of it at 100.
        func climb(_ value: Double, _ calm: Double, _ high: Double, _ weight: Double) -> Double {
            value <= calm ? 0 : value > high ? weight * (value - calm) / (100 - calm) : weight / 2 * (value - calm) / (high - calm)
        }
        func percent(_ value: Double) -> String { "\(Int(value.rounded()))%" }

        let busiest = topProcesses?.max { $0.cpu < $1.cpu }?.name
        add("Processor", "\(percent(cpu.usage)) busy", busiest.map { "“\($0)” works the most. Quit it if you don’t need it." } ?? "Quit the apps you’re not using.", climb(cpu.usage, 50, 85, 30), isHigh: cpu.usage > 85)
        let pressure: Double = memory.pressure == "critical" ? 15 : memory.pressure == "warn" ? 5 : 0
        add("Memory", "\(percent(memory.usedPercent)) used" + (pressure > 0 ? ", under pressure" : ""), "Quit the apps you’re not using.", climb(memory.usedPercent, 70, 88, 25) + pressure, isHigh: memory.usedPercent > 88 || pressure > 5)
        if let disk { add("Disk", "\(percent(disk.usedPercent)) full", "Clean, Files and AI and dev show what can go.", climb(disk.usedPercent, 80, 93, 20), isHigh: disk.usedPercent > 93 || disk.usedPercent >= 90 && disk.total - disk.used < 30e9) }
        if let heat = thermal?.cpuTemp { add("Temperature", "\(Int(heat.rounded())) °C", "Give your Mac some air.", heat > 85 ? 15 : max(0, 15 * (heat - 65) / 20), isHigh: heat > 85) }
        let flow = (diskIo?.readRate ?? 0) + (diskIo?.writeRate ?? 0)
        add("Disk activity", "\(Int(flow.rounded())) MB/s", "It ends with the copy or the download at work.", flow > 150 ? 10 : max(0, (flow - 50) / 10), isHigh: flow > 150)
        if let battery = batteries?.first {
            let asks = ["check battery", "permanent battery failure", "service recommended", "service battery", "replace soon", "replace now"].contains(battery.health?.lowercased() ?? "")
            let isWorn = battery.capacity > 0 && battery.capacity < 80, isOver = battery.capacity > 0 && battery.capacity < 60, cycles = battery.cycleCount ?? 0
            let value = isWorn ? "\(battery.capacity)% of its first capacity" : asks ? "Asks for service" : "\(cycles) cycles"
            add("Battery", value, "Apple can replace it.", asks || isOver ? 5 : isWorn || cycles > 1000 ? 2 : 0, isHigh: asks || isOver)
        }
        let days = (uptimeSeconds ?? 0) / 86400
        add("Uptime", "\(Int(days)) days since last restart", "Restart your Mac. \(Self.uptimeNote)", days > 14 ? 3 : days > 7 ? 1 : 0)
        // Whatever the rest says, 44 is the most.
        if disks?.contains(where: { $0.smartStatus?.lowercased().contains("fail") == true }) == true { add("Disk health", "Signs of failure", "Back up your files right now.", max(1, 56 - found.reduce(0) { $0 + $1.points }), isHigh: true) }

        found.sort { $0.points > $1.points }
        let lost = 100 - healthScore, whole = found.reduce(0) { $0 + $1.points }
        guard abs(min(100, whole) - Double(lost)) <= 1.5 else { return found.map(\.loss) }
        // Mole drops the decimals of its total: the points of the lines add up to it.
        var points = found.map { Int($0.points) }
        for n in found.indices.sorted(by: { found[$0].points - Double(points[$0]) > found[$1].points - Double(points[$1]) }) where points.reduce(0, +) < lost { points[n] += 1 }
        return zip(found, points).map { one, points in var loss = one.loss; loss.points = points; return loss }.filter { $0.points! > 0 }
    }
}
