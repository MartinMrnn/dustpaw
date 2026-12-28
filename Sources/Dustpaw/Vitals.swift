import Foundation
import IOKit.ps

/// What the menu bar shows. Read from macOS without Mole: this one is always there, so it has to stay small. 0 or nil for what nobody asked for.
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
    /// nil at the first reading, and offline.
    var traffic: Traffic?
    /// The ones that can leave, without the one of this Mac.
    var disks: [Disk] = []
    /// The first one to run out comes first.
    var devices: [Device] = []

    /// In bytes per second.
    struct Traffic: Equatable, Sendable { let down: Double, up: Double }
    struct Disk: Equatable, Sendable { let name: String, path: String, free: Double, size: Double }
    struct Device: Equatable, Sendable {
        let name: String, kind: String, percent: Double
    }

    /// What the processor did since it started. Only the difference between two of them says something.
    struct Ticks: Sendable {
        let busy: Double, all: Double
        func busy(since old: Ticks) -> Double? { all > old.all && busy >= old.busy ? (busy - old.busy) / (all - old.all) * 100 : nil }
    }

    struct Bytes: Equatable, Sendable { let down: UInt32, up: UInt32 }
    /// What says nothing alone, only next to an older one.
    struct Counts: Sendable {
        let date: ContinuousClock.Instant
        var ticks: Ticks?
        /// For each way out of this Mac.
        var bytes: [String: Bytes] = [:]

        /// A counter that started again counts for nothing: it happens every 4 GB too.
        func traffic(since old: Counts) -> Traffic? {
            let seconds = (date - old.date) / .seconds(1)
            guard seconds > 0, !bytes.isEmpty else { return nil }
            var down = 0.0, up = 0.0
            for (name, now) in bytes {
                guard let before = old.bytes[name] else { continue }
                if now.down > before.down { down += Double(now.down - before.down) }
                if now.up > before.up { up += Double(now.up - before.up) }
            }
            return Traffic(down: down / seconds, up: up / seconds)
        }
    }

    /// A few milliseconds, off the main thread, and only what the widgets need. The battery always: it can stop "Keep awake".
    static func read(for widgets: Set<BarWidget>, since old: Counts?) async -> (vitals: Vitals, counts: Counts) {
        let now = Counts(date: .now, ticks: widgets.contains(.processor) ? ticks() : nil, bytes: widgets.contains(.network) ? network().bytes : [:])
        let room = widgets.contains(.storage) ? storage() : (free: 0, disk: 0), hasMemory = widgets.contains(.memory)
        let memory = hasMemory ? Double(ProcessInfo.processInfo.physicalMemory) : 0
        return (Vitals(free: room.free, disk: room.disk, used: hasMemory ? memory - unused() : 0, memory: memory, pressure: hasMemory ? pressure() : nil,
                       busy: old?.ticks.flatMap { now.ticks?.busy(since: $0) }, heat: widgets.contains(.processor) ? Sensors.read([.temperature]).heat?.chip : nil, power: power(),
                       traffic: old.flatMap(now.traffic), disks: widgets.contains(.storage) ? disks() : []), now)
    }

    // MARK: storage

    private static func storage() -> (free: Double, disk: Double) {
        // As in the Finder: with what macOS empties by itself when it needs the room.
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey])
        // 0 where macOS does not keep that count.
        let free = values?.volumeAvailableCapacityForImportantUsage.flatMap { $0 > 0 ? Double($0) : nil } ?? Double(values?.volumeAvailableCapacity ?? 0)
        return (free, Double(values?.volumeTotalCapacity ?? 0))
    }
    /// Its size is asked from the disk itself: nothing on it is opened.
    private static func disks() -> [Disk] {
        let first: Set<URLResourceKey> = [.volumeIsLocalKey, .volumeIsRootFileSystemKey, .volumeIsInternalKey, .volumeIsEjectableKey], then: Set<URLResourceKey> = [.volumeLocalizedNameKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []).compactMap { url in
            // A server that does not answer would stop everything: only what is plugged in.
            guard let facts = try? url.resourceValues(forKeys: first), facts.volumeIsLocal == true,
                  canLeave(isRoot: facts.volumeIsRootFileSystem == true, isInternal: facts.volumeIsInternal, isEjectable: facts.volumeIsEjectable == true),
                  let disk = try? url.resourceValues(forKeys: then), let size = disk.volumeTotalCapacity, size > 0 else { return nil }
            return Disk(name: disk.volumeLocalizedName ?? url.lastPathComponent, path: url.path, free: Double(disk.volumeAvailableCapacity ?? 0), size: Double(size))
        }
    }
    /// macOS does not always say that a disk image is outside, nor that a USB disk can be ejected.
    static func canLeave(isRoot: Bool, isInternal: Bool?, isEjectable: Bool) -> Bool { !isRoot && (isEjectable || isInternal == false) }

    // MARK: network

    /// The cables and the Wi-Fi: a VPN goes through them, and would count twice. The address is the one of the first that has one.
    static func network() -> (bytes: [String: Bytes], address: String?) {
        var list: UnsafeMutablePointer<ifaddrs>?, bytes: [String: Bytes] = [:], addresses: [String: String] = [:]
        guard getifaddrs(&list) == 0 else { return ([:], nil) }
        defer { freeifaddrs(list) }
        var next = list
        while let one = next?.pointee {
            next = one.ifa_next
            guard let address = one.ifa_addr, one.ifa_flags & UInt32(IFF_RUNNING) != 0 else { continue }
            let name = String(cString: one.ifa_name)
            guard name.hasPrefix("en") else { continue }
            if address.pointee.sa_family == UInt8(AF_LINK), let data = one.ifa_data?.assumingMemoryBound(to: if_data.self).pointee {
                bytes[name] = Bytes(down: data.ifi_ibytes, up: data.ifi_obytes)
            } else if address.pointee.sa_family == UInt8(AF_INET) {
                var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 { addresses[name] = String(cString: text) }
            }
        }
        // Without an address, nothing goes through.
        return (bytes.filter { addresses[$0.key] != nil }, addresses.min { $0.key < $1.key }?.value)
    }

    // MARK: what takes longer

    /// About 0.1 s. Mole asks the same tool: no permission.
    static func devices() async -> [Device] { await profile("SPBluetoothDataType").map(devices) ?? [] }
    static func devices(_ json: Data) -> [Device] {
        let parts = (try? JSONSerialization.jsonObject(with: json) as? [String: Any])?["SPBluetoothDataType"] as? [[String: Any]] ?? []
        let found = parts.flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }.flatMap { $0 }
        return found.compactMap { name, facts in
            guard let facts = facts as? [String: Any] else { return nil }
            // The first ear to run out counts. The case has its own light.
            let levels = ["Main", "Left", "Right"].compactMap { percent(facts["device_batteryLevel\($0)"]) }
            return levels.min().map { Device(name: name, kind: facts["device_minorType"] as? String ?? name, percent: $0) }
        }
        .sorted { ($0.percent, $0.name) < ($1.percent, $1.name) }
    }
    /// The capacity that macOS shows: the one of the battery itself is a few points lower.
    static func capacity() async -> Double? { await profile("SPPowerDataType").flatMap(capacity) }
    static func capacity(_ json: Data) -> Double? {
        let parts = (try? JSONSerialization.jsonObject(with: json) as? [String: Any])?["SPPowerDataType"] as? [[String: Any]] ?? []
        return parts.lazy.compactMap { percent(($0["sppower_battery_health_info"] as? [String: Any])?["sppower_battery_health_maximum_capacity"]) }.first
    }
    private static func percent(_ value: Any?) -> Double? { (value as? String)?.firstMatch(of: /\d+/).flatMap { Double($0.output) } }
    private static func profile(_ part: String) async -> Data? {
        await within(.seconds(1)) { try? await Data(Mole.output([part, "-json"], executable: "/usr/sbin/system_profiler").utf8) }
    }
    /// The panel does not wait for a tool that is stuck.
    static func within<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async -> T?) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask(operation: work)
            group.addTask { try? await Task.sleep(for: limit); return nil }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }

    /// What this Mac uses now, in watts, and how many times its battery was charged.
    static func use() -> (watts: Double?, cycles: Int?) {
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard battery != 0 else { return (nil, nil) }
        defer { IOObjectRelease(battery) }
        func fact(_ name: String) -> Any? { IORegistryEntryCreateCFProperty(battery, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
        let load = (fact("PowerTelemetryData") as? [String: Any])?["SystemLoad"] as? Double
        return (load.flatMap { $0 > 0 ? $0 / 1000 : nil }, fact("CycleCount") as? Int)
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
