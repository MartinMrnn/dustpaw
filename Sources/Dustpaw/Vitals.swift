import Foundation
import IOKit.ps

/// What the menu bar shows. Read from macOS without Mole: this one is always there, so it has to stay small.
struct Vitals: Equatable, Sendable {
    struct Power: Equatable, Sendable {
        let percent: Double, isPlugged: Bool, isCharging: Bool
        /// Until it is empty, or full. nil while macOS counts.
        let minutes: Int?
        var isAlmostEmpty: Bool { Mark.battery(percent, isPlugged: isPlugged) == .critical }

        var line: String {
            let time = minutes.map(hoursAndMinutes)
            if isCharging { return time.map { "Full in \($0)" } ?? "Charging" }
            return isPlugged ? percent >= 99 ? "On power, full" : "On power" : time.map { "\($0) left" } ?? "On battery"
        }
    }
    let free: Double, disk: Double, used: Double, memory: Double
    /// macOS says when it runs short: used memory alone says nothing.
    var pressure: Mood.Level?
    /// In percent, nil at the first reading.
    let busy: Double?
    /// The hottest point of the chip.
    let heat: Double?
    /// nil without a battery.
    let power: Power?

    /// What the processor did since it started. Only the difference between two of them says something.
    struct Ticks: Sendable {
        let busy: Double, all: Double
        func busy(since old: Ticks) -> Double? { all > old.all && busy >= old.busy ? (busy - old.busy) / (all - old.all) * 100 : nil }
    }

    /// A few milliseconds, off the main thread.
    static func read(since old: Ticks?) async -> (vitals: Vitals, ticks: Ticks?) {
        // As in the Finder: with what macOS empties by itself when it needs the room.
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey])
        let memory = Double(ProcessInfo.processInfo.physicalMemory), now = ticks()
        // 0 where macOS does not keep that count.
        let free = values?.volumeAvailableCapacityForImportantUsage.flatMap { $0 > 0 ? Double($0) : nil } ?? Double(values?.volumeAvailableCapacity ?? 0)
        return (Vitals(free: free, disk: Double(values?.volumeTotalCapacity ?? 0), used: memory - unused(), memory: memory, pressure: pressure(),
                       busy: old.flatMap { now?.busy(since: $0) }, heat: Sensors.read([.temperature]).heat?.chip, power: power()), now)
    }

    private static let host = mach_host_self()
    private static func ticks() -> Ticks? {
        var load = host_cpu_load_info(), count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let answer = withUnsafeMutablePointer(to: &load) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) } }
        guard answer == KERN_SUCCESS else { return nil }
        // In this order: user, system, idle, nice.
        let t = load.cpu_ticks, busy = Double(t.0) + Double(t.1) + Double(t.3)
        return Ticks(busy: busy, all: busy + Double(t.2))
    }
    /// Free, or ready to be used again: Mole counts the same way.
    private static func unused() -> Double {
        var pages = vm_statistics64(), count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let answer = withUnsafeMutablePointer(to: &pages) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) } }
        return answer == KERN_SUCCESS ? (Double(pages.free_count) + Double(pages.inactive_count)) * Double(sysconf(_SC_PAGESIZE)) : 0
    }
    private static func pressure() -> Mood.Level? {
        var level: Int32 = 0, size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return nil }
        return pressure(level)
    }
    /// 1 is normal.
    static func pressure(_ level: Int32) -> Mood.Level? { level == 4 ? .critical : level == 2 ? .warning : nil }
    static func power() -> Power? {
        guard let all = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(all)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        return list.lazy.compactMap { (IOPSGetPowerSourceDescription(all, $0)?.takeUnretainedValue() as? [String: Any]).flatMap(power) }.first
    }
    static func power(_ facts: [String: Any]) -> Power? {
        guard facts["Type"] as? String == "InternalBattery", let now = facts["Current Capacity"] as? Int, let most = facts["Max Capacity"] as? Int, most > 0 else { return nil }
        let isCharging = facts["Is Charging"] as? Bool ?? false, minutes = facts[isCharging ? "Time to Full Charge" : "Time to Empty"] as? Int ?? 0
        return Power(percent: Double(now) / Double(most) * 100, isPlugged: facts["Power Source State"] as? String == "AC Power", isCharging: isCharging, minutes: minutes > 0 ? minutes : nil)
    }
}

/// "6h 42m"
func hoursAndMinutes(_ minutes: Int) -> String { minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m" }
