import Foundation
import IOKit

/// What macOS tells without a password and Mole does not. It only reads.
enum Sensors {
    struct Heat: Equatable { let chip: Double; let storage: Double?; let battery: Double? }
    /// `path`: the app itself, for its icon. nil for a plain program.
    /// `time`: what it took of the processor since it started, in seconds.
    struct App: Equatable { let name: String; var bytes: Double; let path: String?; var time = 0.0 }
    struct Reading { var heat: Heat?; var graphics: Double?; var apps: [App] = [] }

    /// 60 ms for the three: never on the main thread.
    static func read(_ widgets: Set<WidgetKind>) -> Reading {
        Reading(heat: widgets.contains(.temperature) ? heat(temperatures()) : nil,
                graphics: widgets.contains(.graphics) ? graphics() : nil,
                apps: widgets.contains(.appMemory) ? apps(processes()) : [])
    }

    // MARK: temperature

    /// The hottest point of the chip. Some sensors answer nonsense: only what a Mac can reach counts.
    static func heat(_ temperatures: [(sensor: String, celsius: Double)]) -> Heat? {
        func hottest(_ sensor: String) -> Double? { temperatures.filter { $0.sensor.hasPrefix(sensor) && $0.celsius > 0 && $0.celsius < 130 }.map(\.celsius).max() }
        return hottest("PMU tdie").map { Heat(chip: $0, storage: hottest("NAND"), battery: hottest("gas gauge battery")) }
    }

    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias Match = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias Services = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias Property = @convention(c) (AnyObject, CFString) -> Unmanaged<CFTypeRef>?
    private typealias Event = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias Value = @convention(c) (AnyObject, Int32) -> Double

    /// Apple does not document these: looked up by name, so that a macOS without them has no temperature instead of no Dustpaw.
    private static func function<T>(_ name: String, _ type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }

    /// The client has to live as long as its sensors.
    private static let thermometers: (client: AnyObject, sensors: [(name: String, service: AnyObject)])? = {
        guard let create = function("IOHIDEventSystemClientCreate", Create.self), let match = function("IOHIDEventSystemClientSetMatching", Match.self),
              let services = function("IOHIDEventSystemClientCopyServices", Services.self), let property = function("IOHIDServiceClientCopyProperty", Property.self),
              let client = create(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
        // Apple's own page, temperature sensors.
        _ = match(client, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary)
        let found = services(client)?.takeRetainedValue() as? [AnyObject] ?? []
        return (client, found.compactMap { service in
            guard let name = property(service, "Product" as CFString)?.takeRetainedValue() as? String,
                  ["PMU tdie", "NAND", "gas gauge battery"].contains(where: name.hasPrefix) else { return nil }
            return (name, service)
        })
    }()

    private static func temperatures() -> [(sensor: String, celsius: Double)] {
        guard let event = function("IOHIDServiceClientCopyEvent", Event.self), let value = function("IOHIDEventGetFloatValue", Value.self) else { return [] }
        return (thermometers?.sensors ?? []).compactMap { sensor in
            // 15 is a temperature, its first field is in degrees Celsius.
            event(sensor.service, 15, 0, 0).map { (sensor.name, value($0.takeRetainedValue(), 15 << 16)) }
        }
    }

    // MARK: graphics

    /// How busy the graphics processor is, in percent.
    private static func graphics() -> Double? {
        var list: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &list) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(list) }
        var busiest: Double?
        while case let service = IOIteratorNext(list), service != 0 {
            defer { IOObjectRelease(service) }
            let facts = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any]
            if let percent = facts?["Device Utilization %"] as? Double { busiest = max(busiest ?? 0, percent) }
        }
        return busiest
    }

    // MARK: memory by app

    /// An app is many processes, up to dozens for a browser: together, they say what it really takes.
    static func apps(_ processes: [(path: String, bytes: Double, time: Double)]) -> [App] {
        var apps: [String: App] = [:]
        for process in processes where !process.path.isEmpty {
            let app = process.path.range(of: ".app/").map { String(process.path[..<$0.lowerBound]) }
            let name = String((app ?? process.path).split(separator: "/").last ?? "")
            var one = apps[name] ?? App(name: name, bytes: 0, path: app.map { $0 + ".app" })
            one.bytes += process.bytes
            one.time += process.time
            apps[name] = one
        }
        return apps.values.sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) }
    }

    /// What each app took of the whole processor between two readings, in percent. "macOS" is the rest: it does not answer for its own processes.
    static func loads(_ now: [App], since old: [App], seconds: Double, cores: Int, busy: Double?) -> [(app: App, percent: Double)] {
        guard seconds > 0 else { return [] }
        let before = Dictionary(old.map { ($0.name, $0.time) }) { $1 }
        var loads = now.compactMap { app in before[app.name].map { (app: app, percent: max(0, app.time - $0) / seconds / Double(cores) * 100) } }.filter { $0.percent > 0 }
        let rest = (busy ?? 0) - loads.reduce(0) { $0 + $1.percent }
        if rest > 0 { loads.append((App(name: "macOS", bytes: 0, path: nil), rest)) }
        return loads.sorted { ($0.percent, $1.app.name) > ($1.percent, $0.app.name) }
    }

    /// The chip counts in its own units.
    private static let second: Double = {
        var base = mach_timebase_info()
        mach_timebase_info(&base)
        return 1e9 * Double(base.denom) / Double(base.numer)
    }()

    /// The figure of Activity Monitor. macOS answers for the user's own processes only.
    private static func processes() -> [(path: String, bytes: Double, time: Double)] {
        // Room for the ones that start in between.
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(0, count)).compactMap { pid in
            var usage = rusage_info_v4()
            let answer = withUnsafeMutablePointer(to: &usage) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
            var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            guard answer == 0, proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
            return (String(cString: path), Double(usage.ri_phys_footprint), (Double(usage.ri_user_time) + Double(usage.ri_system_time)) / second)
        }
    }
}
