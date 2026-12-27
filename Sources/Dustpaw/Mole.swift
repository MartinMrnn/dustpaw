import Foundation

/// One line of `mo status --watch`. Go writes `null` for empty lists, hence the optionals.
struct Snapshot: Decodable {
    struct Hardware: Decodable { let model: String; let cpuModel: String }
    struct CPU: Decodable { let usage: Double; let perCore: [Double]?; let load1: Double; let logicalCpu: Int }
    struct Memory: Decodable { let used: Double; let total: Double; let usedPercent: Double; let swapUsed: Double; let cached: Double?; let pressure: String }
    struct Disk: Decodable { let used: Double; let total: Double; let usedPercent: Double; let external: Bool; let smartStatus: String? }
    struct Network: Decodable { let rxRateMbs: Double; let txRateMbs: Double }
    struct Battery: Decodable {
        let percent: Double; let status: String; let timeLeft: String; let capacity: Int; let cycleCount: Int?
        var health: String?
        /// Apple plans 1000 cycles for every MacBook this app runs on: that makes a life of 80 years.
        var humanYears: Int? { cycleCount.map { Int((Double($0) * 80 / 1000).rounded()) } }
    }
    struct Thermal: Decodable { let batteryPower: Double?; let cpuTemp: Double? }
    struct Proc: Decodable, Identifiable {
        let pid: Int; let name: String; let cpu: Double; let memoryBytes: Double
        var id: Int { pid }
    }
    struct Alert: Decodable { let name: String? }
    struct DiskIO: Decodable { let readRate: Double; let writeRate: Double }
    struct Bluetooth: Decodable {
        let name: String; let connected: Bool?; let battery: String?
        /// "Left 100 %, Right 97 %": the first one to run out counts.
        var level: Double? { connected == false ? nil : battery?.matches(of: /\d+/).compactMap { Double($0.output) }.min() }
    }

    let hardware: Hardware
    let healthScore: Int
    let healthScoreMsg: String?
    let cpu: CPU
    let memory: Memory
    let disks: [Disk]?
    let network: [Network]?
    let batteries: [Battery]?
    let thermal: Thermal?
    let topProcesses: [Proc]?
    let processAlerts: [Alert]?
    let diskIo: DiskIO?
    let bluetooth: [Bluetooth]?
    let uptime: String?
    let uptimeSeconds: Double?
    let procs: Int?

    /// Mole's own grade: "Good: Disk Almost Full".
    var healthLevel: Mood.Level {
        switch healthScoreMsg?.prefix(while: \.isLetter) {
        case "Excellent", "Good": .good
        case "Fair": .warning
        case nil: .busy
        default: .critical
        }
    }
    var disk: Disk? { disks?.first { !$0.external } }

    static func decode(_ line: String) throws -> Snapshot {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Snapshot.self, from: Data(line.utf8))
    }
}

/// `mo history --json`: every run, previews included, wherever it was started.
struct History: Decodable {
    struct Session: Decodable, Identifiable {
        let command: String; let runId: String; let endedAt: String?; let items: Int?; let size: String?
        var id: String { runId }
        var isPreview: Bool { command.hasSuffix("-dry-run") }
        var action: Action? { Action(rawValue: command.replacing("-dry-run", with: "")) }
        var ended: Date? { endedAt.flatMap(Mole.dates.date) }
        /// Mole starts each name with the date: "20261222180000-411-7-9".
        var started: Date? {
            guard let m = runId.prefixMatch(of: /(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)/) else { return nil }
            return Mole.dates.date(from: "\(m.1)-\(m.2)-\(m.3) \(m.4):\(m.5):\(m.6)")
        }
        var date: Date { ended ?? started ?? .distantPast }
    }
    struct Logs: Decodable { let operations: String }
    let sessions: [Session]
    let logs: Logs?

    static func decode(_ json: String) throws -> History {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let all = try decoder.decode(History.self, from: Data(json.utf8))
        // A cancelled preview taught nothing: only finished ones are worth a line.
        return History(sessions: all.sessions.filter { $0.action != nil && ($0.ended != nil || !$0.isPreview) }, logs: all.logs)
    }
}

enum Action: String, Codable { case clean, optimize }

/// What one Mole run has printed so far.
struct Run {
    enum Status { case done, skipped, unavailable, review }
    /// `text` is Mole's line, `name` what comes before its first separator.
    struct Step {
        let status: Status; let name: String; let text: String; let bytes: Double
        /// Of a line to review: "AI agent worktrees · 2.11GB · my-project · ~/dev/my-project/.claude/worktrees".
        private var parts: [Substring] { text.split(separator: " · ") }
        var path: String? { parts.last.flatMap { $0.hasPrefix("~/") || $0.hasPrefix("/") ? NSString(string: String($0)).expandingTildeInPath : nil } }
        var owner: String? { path != nil && parts.count > 3 ? String(parts[2]) : nil }
    }
    struct Section: Identifiable {
        let id: Int; let title: String; var steps: [Step] = []
        /// Good to 2 %: some lines count the same files. The report has the exact figures.
        var bytes: Double { steps.filter { $0.status == .done }.reduce(0) { $0 + $1.bytes } }
    }

    let action: Action
    let isPreview: Bool
    let started = Date()
    /// How many sections the last run had, for the progress bar.
    let expectedSections: Int
    /// One of the two scans of a checkup.
    var isCheckup = false
    /// From 0 to 1, by the sections Mole went through.
    var part: Double { min(1, max(0, Double(sections.count) - 0.5) / Double(max(expectedSections, sections.count, 1))) }

    private(set) var sections: [Section] = []
    private(set) var summary: [String] = []
    private var rulers = 0

    init(action: Action, isPreview: Bool, expectedSections: Int? = nil) {
        self.action = action; self.isPreview = isPreview
        self.expectedSections = expectedSections ?? (action == .clean ? 14 : 19)
    }

    var steps: [Step] { sections.flatMap(\.steps) }
    var isComplete: Bool { rulers >= 2 }

    private var totalLine: String? { summary.first { $0.hasPrefix("Potential space:") || $0.hasPrefix("Removed:") } }
    var total: String? { totalLine.flatMap(Self.size) }
    var totalBytes: Double { totalLine.map(Self.bytes) ?? 0 }
    /// Every path behind the preview's total.
    var listPath: String? { summary.first { $0.hasPrefix("Detailed file list: ") }.map { String($0.dropFirst("Detailed file list: ".count)) } }
    /// "Would apply 3 optimizations" / "Applied 3 optimizations, …"
    var optimizations: Int? {
        summary.first { $0.contains("optimizations") }?.firstMatch(of: /\d+/).flatMap { Int($0.output) }
    }
    /// Apps Mole left alone because they were open.
    var skippedApps: String? {
        summary.first { $0.hasPrefix("Skipped in this preview · ") }.map { String($0.dropFirst("Skipped in this preview · ".count)) }
    }

    mutating func ingest(_ raw: String) {
        let line = raw.replacing(/\u{1B}\[[0-9;?]*[A-Za-z]/, with: "").trimmingCharacters(in: .whitespaces)
        if line.isEmpty { return }
        if line.hasPrefix("=====") { rulers += 1; return }
        if rulers == 1 { summary.append(line); return }
        if rulers > 1 { return }
        if line.hasPrefix("➤ ") {
            sections.append(Section(id: sections.count, title: String(line.dropFirst(2))))
            return
        }
        guard !sections.isEmpty, let mark = line.first, line.dropFirst().first == " " else { return }
        let status: Status
        switch mark {
        case "○", "✓": status = .done
        case "◎": status = .skipped
        case "-": status = .unavailable
        case "⊙": status = .review
        default: return
        }
        let text = String(line.dropFirst(2))
        let cut = text.firstRange(of: #/ · |, would clean /#)
        sections[sections.count - 1].steps.append(
            Step(status: status, name: String(text[..<(cut?.lowerBound ?? text.endIndex)]), text: text, bytes: cut.map { Self.bytes(in: String(text[$0.upperBound...])) } ?? 0))
    }

    private static let units: [Substring: (label: String, factor: Double)] =
        ["B": ("bytes", 1), "KB": ("kB", 1e3), "MB": ("MB", 1e6), "GB": ("GB", 1e9), "TB": ("TB", 1e12)]

    /// Mole's figure with a space, digits untouched: "23.87GB" → "23.87 GB".
    static func size(in text: String) -> String? {
        guard let m = text.firstMatch(of: /(\d+(?:\.\d+)?)(TB|GB|MB|KB|B)(\+?)/), let unit = units[m.2] else { return nil }
        return m.1 + "\u{00A0}" + unit.label + (m.3.isEmpty ? "" : " or more")
    }
    static func bytes(in text: String) -> Double {
        guard let m = text.firstMatch(of: /(\d+(?:\.\d+)?)(TB|GB|MB|KB|B)/) else { return 0 }
        return (Double(m.1) ?? 0) * (units[m.2]?.factor ?? 0)
    }
}

enum Mole {
    struct Failure: LocalizedError {
        let code: Int32
        var errorDescription: String? { "Mole stopped with code \(code)." }
    }

    /// Mole gives up on a folder after 30 seconds: too short for a cache of 100,000 files. The variable comes from its own `timeouts.sh`.
    static let patience = ["MOLE_TIMEOUT_DISK_VERIFY_SEC": "600"]

    /// How Mole writes dates, in its history and its log.
    static let dates: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private static let home = FileManager.default.homeDirectoryForCurrentUser.path

    /// DUSTPAW_MOLE points the tests at a fake Mole that deletes nothing.
    static let executable: String? = [
        ProcessInfo.processInfo.environment["DUSTPAW_MOLE"],
        "\(home)/.local/bin/mo", "/opt/homebrew/bin/mo", "/usr/local/bin/mo",
    ].compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0) }

    private static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        // shortcut: fixed PATH, read it from the login shell if Mole must find tools installed elsewhere
        env["PATH"] = "\(home)/.local/bin:\(home)/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["NO_COLOR"] = "1"
        // Without a terminal Mole asks for the admin password in its own dialog. Refuse that dialog only:
        // Mole then skips the tasks that need admin rights.
        env["BASH_FUNC_osascript%%"] = #"() { case "$*" in *"with hidden answer"*) return 1;; esac; command osascript "$@"; }"#
        return env
    }

    /// What Mole protects when the user has no list, read from Mole itself so that an update cannot make it stale.
    static func defaultProtections(_ executable: String? = executable) async throws -> [String] {
        guard let executable else { throw Shield.Failure() }
        let launcher = URL(fileURLWithPath: executable).resolvingSymlinksInPath().deletingLastPathComponent().appending(path: "mole").path
        // Mole's own installer writes its folder in the launcher. Homebrew leaves the launcher in that folder.
        let script = #"SCRIPT_DIR=$(dirname "$1"); eval "$(grep -m1 "^SCRIPT_DIR=['\"]*/" "$1")" && source "$SCRIPT_DIR/lib/core/base.sh" && printf '%s\n' "${DEFAULT_WHITELIST_PATTERNS[@]}""#
        var found: [String] = []
        for try await line in lines(["-c", script, "dustpaw", launcher], executable: "/bin/bash") where !line.isEmpty { found.append(line) }
        guard found.contains(where: { $0.hasPrefix("/") }) else { throw Shield.Failure() }
        return found
    }

    /// Runs `mo` and yields its output line by line. Cancelling the task that reads it stops Mole and its children.
    /// `onExit` is called once Mole is really gone, however it ended.
    static func lines(_ arguments: [String], executable: String? = executable, adding extra: [String: String] = [:], withErrors: Bool = false, endings: Set<UInt8> = [0x0A], onExit: @escaping @Sendable () -> Void = {}) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            guard let executable else { onExit(); continuation.finish(throwing: CocoaError(.fileNoSuchFile)); return }
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.environment = environment.merging(extra) { $1 }
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = pipe
            process.standardError = withErrors ? pipe : FileHandle.nullDevice
            process.terminationHandler = { _ in onExit() }
            var buffer = Data()
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                buffer.append(chunk)
                while let newline = buffer.firstIndex(where: endings.contains) {
                    continuation.yield(String(decoding: buffer[..<newline], as: UTF8.self))
                    buffer = Data(buffer[(newline + 1)...])
                }
                guard chunk.isEmpty else { return }
                handle.readabilityHandler = nil
                if !buffer.isEmpty { continuation.yield(String(decoding: buffer, as: UTF8.self)) }
                process.waitUntilExit()
                continuation.finish(throwing: process.terminationStatus == 0 ? nil : Failure(code: process.terminationStatus))
            }
            continuation.onTermination = { reason in
                guard case .cancelled = reason, process.isRunning else { return }
                let pid = process.processIdentifier
                // Process puts its child in its own group; the check keeps us from ever signalling ourselves.
                if getpgid(pid) == pid { kill(-pid, SIGTERM) } else { process.terminate() }
            }
            do { try process.run() } catch { onExit(); continuation.finish(throwing: error) }
        }
    }

    static func output(_ arguments: [String], executable: String? = executable) async throws -> String {
        try await lines(arguments, executable: executable).reduce(into: "") { $0 += $1 + "\n" }
    }
}
