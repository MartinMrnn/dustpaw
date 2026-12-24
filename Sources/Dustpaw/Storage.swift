import Foundation

/// What fills the disk, for two widgets of the Overview. Everything here reads, nothing writes.
struct Storage: Sendable {
    /// Where an app comes from.
    enum Source: String, CaseIterable, Sendable {
        case downloaded = "Downloaded", store = "App Store", apple = "Apple"

        init(of app: String) {
            func has(_ file: String) -> Bool { FileManager.default.fileExists(atPath: app + file) }
            if app.hasPrefix("/System/") || Bundle(path: app)?.bundleIdentifier?.hasPrefix("com.apple.") == true { self = .apple }
            // The second one is how iPhone and iPad apps are stored.
            else if has("/Contents/_MASReceipt/receipt") || has("/Wrapper") { self = .store }
            else { self = .downloaded }
        }
    }
    struct Part: Equatable, Sendable {
        let name: String
        let bytes: Int
        /// What is in Other, the biggest first. No size: macOS blocks it, or it is still being read.
        var holds: [Part] = []
    }

    let sources: [Source: Int]
    /// What is not in the home folder's own files: macOS, App data, Caches, Developer.
    let shares: [String: Int]
    var date = Date.now
    /// With what is in the home folder.
    var isWhole = true

    static func read(_ home: URL, isWhole: Bool) async -> Storage {
        @Sendable func weight(_ folder: String) -> Int { isWhole ? HomeScan.weight(of: home.appending(path: folder)) : 0 }
        // All at once, or it takes twice as long. The containers of other apps are left out: macOS would ask about each reading.
        async let data = weight("Library/Application Support"), caches = weight("Library/Caches")
        async let tools = weight("Library/Developer") + HomeScan.weight(of: URL(fileURLWithPath: "/Library/Developer"))
        let own = HomeScan.apps(in: [URL(fileURLWithPath: "/System/Applications")])
        let apps = own + HomeScan.apps(in: [URL(fileURLWithPath: "/Applications"), home.appending(path: "Applications")])
        return await Storage(sources: apps.reduce(into: [:]) { $0[Source(of: $1.path), default: 0] += $1.size }, shares: [
            "macOS": max(0, used(on: "/") + used(on: "/System/Volumes/Preboot") - own.reduce(0) { $0 + $1.size }),
            "App data": data, "Caches": caches, "Developer": tools,
        ], isWhole: isWhole)
    }

    /// The five biggest, then the rest of the disk. What could not be read whole is in the rest: better missing than too small.
    func categories(used: Int, scan: HomeScan?, home: URL) -> [Part] {
        var all = shares, unread: String?
        all["Apps"] = sources.values.reduce(0, +)
        if let scan, !scan.refused.map(\.path).contains(where: FilesModel.asked(in: home).contains) {
            for (kind, size) in scan.kinds { all[kind.rawValue, default: 0] += size }
            if scan.hidesPhotos { all["Photos"] = nil; unread = "Your photos" }
        } else {
            all["Developer"] = nil; unread = "Your files"
        }
        let known = all.filter { $0.value > 0 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { Part(name: $0.key, bytes: $0.value) }
        let top = Array(known.prefix(5)), rest = used - top.reduce(0) { $0 + $1.bytes }
        guard rest > 0 else { return top }
        var holds = (unread.map { [Part(name: $0, bytes: 0)] } ?? []) + known.dropFirst(5)
        let unknown = rest - holds.reduce(0) { $0 + $1.bytes }
        // With something unread, the size of the rest would be read as if it was not in there.
        if unread == nil, !holds.isEmpty, unknown > 0 { holds.append(Part(name: "Everything else", bytes: unknown)) }
        return top + [Part(name: "Other", bytes: rest, holds: holds)]
    }

    /// The volumes of a Mac share their free space, so FileManager gives the same answer for all of them.
    private static func used(on volume: String) -> Int {
        var wanted = attrlist(), answer = [UInt8](repeating: 0, count: 12)
        wanted.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        wanted.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_SPACEUSED)
        // The answer is its own length on 4 bytes, then the size.
        guard getattrlist(volume, &wanted, &answer, answer.count, 0) == 0 else { return 0 }
        return Int(answer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: Int64.self) })
    }
}
