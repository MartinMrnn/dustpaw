import Foundation
import Observation

/// How a tool leaves this Mac.
enum Removal: Equatable, Sendable {
    /// Its installer deletes it: the program to start, and its words.
    case run(URL, [String])
    case trash([URL])
    /// Not for Dustpaw to do: it needs a password, or takes other things with it.
    case copy(String)
    case never

    /// pip and rustup are not in there: scripts may need a library, and rustup takes every Rust program with it.
    private static let known: Set = ["brew", "npm", "pnpm", "bun", "uv", "pipx", "cargo", "claude"]

    init(_ items: [URL], _ command: String?, of file: URL, home: URL, root: URL) {
        guard items.isEmpty else { self = .trash(items); return }
        guard let command else { self = .never; return }
        // Each word was checked: none has a space, nor starts with a dash.
        let words = command.split(separator: " ").map(String.init)
        guard Self.known.contains(words[0]), FileManager.default.isWritableFile(atPath: file.deletingLastPathComponent().path),
              let program = Self.folders(for: file, home: home, root: root).map({ $0.appending(path: words[0]) }).first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else { self = .copy(command); return }
        self = .run(program, words.dropFirst().map { $0.hasPrefix("~/") ? home.path + $0.dropFirst() : $0 })
    }

    /// Where an installer can be: next to what it installed first, since there can be two Homebrews.
    static func folders(for file: URL?, home: URL, root: URL) -> [URL] {
        let own = file.flatMap { file in ["/Cellar/", "/lib/node_modules/"].lazy.compactMap { file.path.range(of: $0) }.first.map { URL(fileURLWithPath: String(file.path[..<$0.lowerBound])).appending(path: "bin") } }
        let nodes = home.appending(path: ".nvm/versions/node"), versions = ((try? FileManager.default.contentsOfDirectory(atPath: nodes.path)) ?? []).sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        return [own].compactMap { $0 } + [".local/bin", ".cargo/bin", ".bun/bin", "Library/pnpm", "Library/pnpm/bin", ".npm-global/bin"].map { home.appending(path: $0) } + ["opt/homebrew/bin", "usr/local/bin"].map { root.appending(path: $0) } + versions.map { nodes.appending(path: $0 + "/bin") }
    }
}

extension Program {
    func removal(home: URL, root: URL) -> Removal { Removal(items, command, of: file, home: home, root: root) }
}
extension Gear {
    func removal(home: URL, root: URL) -> Removal { Removal(items, command, of: file, home: home, root: root) }
}

/// Starts what installed a tool to delete it: directly, without a shell or a password, one at a time.
@MainActor @Observable
final class Installers {
    struct Order: Identifiable, Sendable {
        let id: String, name: String
        /// "Homebrew", or the Trash without one.
        let by: String?
        let bytes: Int?
        let command: String?
        let removal: Removal
        /// What it brought along.
        var others = 0
        var neededBy: [String] = []
    }
    /// All that goes, and what stays with why: to read before saying yes.
    struct Plan: Identifiable { let id = UUID(); var orders: [Order]; var stays: [(name: String, why: String)] = [] }
    enum Step: Equatable { case waiting, going, done, failed(String) }

    var plan: Plan?
    /// How far each order is. Empty before the yes.
    private(set) var steps: [String: Step] = [:]
    private(set) var isRunning = false
    private(set) var isStopping = false

    private let ai: AIModel, trash: Trash
    init(ai: AIModel, trash: Trash) { (self.ai, self.trash) = (ai, trash) }

    func ask(_ programs: [Program]) { show(Plan(orders: programs.compactMap { Self.order($0, ai.sizes, ai.home, ai.root) })) }
    func ask(_ gear: Gear) {
        let removal = gear.removal(home: ai.home, root: ai.root)
        if case .run = removal { show(Plan(orders: [Order(id: gear.id, name: gear.name, by: Tool.claude.rawValue, bytes: gear.bytes, command: gear.command, removal: removal)])) }
    }
    /// All those of a page that nobody uses.
    func askUnused(_ programs: [Program]) { show(Self.unused(programs, sizes: ai.sizes, home: ai.home, root: ai.root)) }
    private func show(_ plan: Plan) { if !isRunning, !plan.orders.isEmpty { (steps, self.plan) = ([:], plan) } }

    nonisolated static func unused(_ programs: [Program], sizes: [String: Int], home: URL, root: URL) -> Plan {
        var plan = Plan(orders: [])
        for one in programs {
            // Without what needs it, would it be one of them?
            var alone = one; alone.neededBy = []
            guard alone.signal() != nil else { continue }
            if !one.neededBy.isEmpty { plan.stays.append((one.name, "Needed by \(one.neededBy.formatted(.list(type: .and).locale(english))).")) }
            else if !one.risks.isEmpty { plan.stays.append((one.name, "Nobody knows what installed it.")) }
            else if let order = order(one, sizes, home, root) { plan.orders.append(order) }
            else { plan.stays.append((one.name, one.command == nil ? "Dustpaw can’t say how to delete it safely." : "Open it to copy its command.")) }
        }
        plan.orders.sort { ($0.bytes ?? 0, $1.name) > ($1.bytes ?? 0, $0.name) }
        return plan
    }
    /// Nil when it is not for Dustpaw to do.
    private nonisolated static func order(_ one: Program, _ sizes: [String: Int], _ home: URL, _ root: URL) -> Order? {
        let removal = one.removal(home: home, root: root)
        let by: String? = switch removal { case .run: one.installer?.rawValue; case .trash: nil; case .copy, .never: "" }
        return by == "" ? nil : Order(id: one.id, name: one.name, by: by, bytes: sizes[one.id], command: one.command, removal: removal, others: one.others, neededBy: one.neededBy)
    }

    /// The one at work ends first: half a tool is worse than a whole one.
    func stop() { if isRunning { isStopping = true } }

    func go(_ plan: Plan) async {
        guard !isRunning else { return }
        (isRunning, isStopping) = (true, false)
        steps = Dictionary(uniqueKeysWithValues: plan.orders.map { ($0.id, .waiting) })
        for order in plan.orders where !isStopping {
            guard case .run(let program, let words) = order.removal else { continue }
            steps[order.id] = .going
            let problem = await run(program, words)
            let isThere = await isThere(order)
            steps[order.id] = problem.map(Step.failed) ?? (isThere ? .failed("\(order.by ?? "It") says it is done, but it is still there.") : .done)
        }
        isRunning = false
        finish(plan)
    }

    private func finish(_ plan: Plan) {
        let binned = isStopping ? [] : plan.orders.filter { if case .trash = $0.removal { true } else { false } }
        let deleted = plan.orders.filter { steps[$0.id] == .done }, failed = plan.orders.contains { if case .failed = steps[$0.id] { true } else { false } }
        let gone = deleted + binned, name = gone.count == 1 ? "“\(gone[0].name)”" : count(gone.count, "tool")
        // In one go, with one way back.
        if !binned.isEmpty {
            let isMoved = trash.move(name, binned.flatMap { order -> [URL] in if case .trash(let items) = order.removal { items } else { [] } },
                                     says: deleted.isEmpty ? "\(name) \(gone.count == 1 ? "is" : "are") in the Trash." : "\(name) are gone, \(binned.count == 1 ? "one" : "\(binned.count)") of them to the Trash.")
            for order in binned where isMoved { steps[order.id] = .done }
        } else if !failed, !deleted.isEmpty { trash.tell("\(name) \(gone.count == 1 ? "is" : "are") gone.") }
        if !failed { self.plan = nil }
        if !deleted.isEmpty { ai.forget(tools: Set(deleted.map(\.id))) }
    }

    /// Its message when it fails.
    private func run(_ program: URL, _ words: [String]) async -> String? {
        let folders = Removal.folders(for: nil, home: ai.home, root: ai.root).map(\.path)
        var extra = Self.quiet, said: [String] = []
        extra["PATH"] = ([program.deletingLastPathComponent().path] + folders + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")
        extra["HOME"] = ai.home.path
        extra["PNPM_HOME"] = ai.home.appending(path: "Library/pnpm").path
        do {
            for try await line in Mole.lines(words, executable: program.path, adding: extra, withErrors: true) { said.append(line) }
            return nil
        } catch let failure as Mole.Failure { return Self.reason(said) ?? "It stopped with code \(failure.code)." } catch { return error.localizedDescription }
    }
    /// They look for news of themselves, or send figures, whatever they are asked. Homebrew takes what came along.
    private static let quiet = ["HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_ANALYTICS": "1", "HOMEBREW_NO_ENV_HINTS": "1", "HOMEBREW_AUTOREMOVE": "1", "NPM_CONFIG_UPDATE_NOTIFIER": "false", "NPM_CONFIG_AUDIT": "false", "NPM_CONFIG_FUND": "false",
                                "DISABLE_AUTOUPDATER": "1", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"]

    /// From the first line that speaks of an error, or the last one.
    nonisolated static func reason(_ lines: [String]) -> String? {
        let lines = lines.map { $0.replacing(/\u{1B}\[[0-9;]*m/, with: "").trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let start = lines.firstIndex { $0.lowercased().contains("error") } ?? lines.indices.last
        return start.map { lines[$0...].prefix(3).joined(separator: "\n") }
    }

    /// Read again from the disk: what an installer says is not a proof.
    private func isThere(_ order: Order) async -> Bool {
        let home = ai.home, root = ai.root, isPlugin = order.by == Tool.claude.rawValue
        return await Task.detached { isPlugin ? Toolbox(home: home).own().gear.contains { $0.id == order.id } : Programs(home: home, root: root).all().contains { $0.id == order.id } }.value
    }
}
