import Foundation
import Observation

/// How something is done to a tool.
enum Way: Equatable, Sendable {
    /// Its installer does it: the program to start, and its words.
    case run(URL, [String])
    case trash([URL])
    /// Not for Dustpaw to do: it needs a password, or touches other things.
    case copy(String)
    case never

    /// pip and rustup are not in there: scripts may need a library, and rustup takes every Rust program with it.
    private static let known: Set = ["brew", "npm", "pnpm", "bun", "uv", "pipx", "cargo", "claude"]

    init(_ command: String?, of file: URL, _ starter: Starter) {
        guard let command else { self = .never; return }
        // Each word was checked: none has a space, nor starts with a dash.
        let words = command.split(separator: " ").map(String.init)
        // Cargo builds a new version on this Mac, sometimes for many minutes.
        guard Self.known.contains(words[0]), !command.hasPrefix("cargo install"), FileManager.default.isWritableFile(atPath: file.deletingLastPathComponent().path), let program = starter.find(words[0], for: file) else { self = .copy(command); return }
        self = .run(program, words.dropFirst().map { $0.hasPrefix("~/") ? starter.home.path + $0.dropFirst() : $0 })
    }
}

extension Program {
    func removal(_ starter: Starter) -> Way { items.isEmpty ? Way(command, of: file, starter) : .trash(items) }
    /// `version` is what its installer said: for libraries, their names.
    func update(to version: String, _ starter: Starter) -> Way { installer == .pip ? upgrade.flatMap { Programs.command($0, version.split(separator: " ").map(String.init)) }.map(Way.copy) ?? .never : Way(upgrade, of: file, starter) }
}
extension Gear {
    func removal(_ starter: Starter) -> Way { items.isEmpty ? Way(command, of: file, starter) : .trash(items) }
}

/// Has tools deleted or updated by what installed them, one at a time.
@MainActor @Observable
final class Installers {
    struct Order: Identifiable, Sendable {
        let id: String, name: String
        /// "Homebrew", or the Trash without one.
        let by: String?
        var bytes: Int?
        let command: String?
        let way: Way
        /// What it brought along.
        var others = 0
        var neededBy: [String] = []
        /// For an update.
        var from: String?, to: String?
        /// Where to read what is new.
        var news: URL?
    }
    /// All that is about to happen, and what is left aside with why: to read before saying yes.
    struct Plan: Identifiable {
        let id = UUID()
        var isUpdate = false
        var orders: [Order] = []
        /// From 1 to 2: one at a time, once its news were opened.
        var big: [Order] = []
        var stays: [(name: String, why: String)] = []
    }
    enum Step: Equatable { case waiting, going, done, failed(String) }

    var plan: Plan?
    /// How far each order is. Empty before the yes.
    private(set) var steps: [String: Step] = [:]
    private(set) var isRunning = false
    private(set) var isStopping = false

    private let ai: AIModel, trash: Trash
    init(ai: AIModel, trash: Trash) { (self.ai, self.trash) = (ai, trash) }

    private func show(_ plan: Plan) { if !isRunning, !(plan.orders + plan.big).isEmpty || !plan.stays.isEmpty { (steps, self.plan) = ([:], plan) } }

    // MARK: removing

    func remove(_ programs: [Program]) { show(Plan(orders: programs.compactMap { Self.removal($0, ai.sizes, ai.starter) })) }
    func remove(_ gear: Gear) {
        let way = gear.removal(ai.starter)
        if case .run = way { show(Plan(orders: [Order(id: gear.id, name: gear.name, by: Tool.claude.rawValue, bytes: gear.bytes, command: gear.command, way: way)])) }
    }
    /// All those of a page that nobody uses.
    func removeUnused(_ programs: [Program]) { show(Self.unused(programs, sizes: ai.sizes, ai.starter)) }

    nonisolated static func unused(_ programs: [Program], sizes: [String: Int], _ starter: Starter) -> Plan {
        var plan = Plan()
        for one in programs {
            // Without what needs it, would it be one of them?
            var alone = one; alone.neededBy = []
            guard alone.signal() != nil else { continue }
            if !one.neededBy.isEmpty { plan.stays.append((one.name, "Needed by \(one.neededBy.formatted(.list(type: .and).locale(english))).")) }
            else if !one.risks.isEmpty { plan.stays.append((one.name, "Nobody knows what installed it.")) }
            else if let order = removal(one, sizes, starter) { plan.orders.append(order) }
            else { plan.stays.append((one.name, one.command == nil ? "Dustpaw can’t say how to delete it safely." : "Open it to copy its command.")) }
        }
        plan.orders.sort { ($0.bytes ?? 0, $1.name) > ($1.bytes ?? 0, $0.name) }
        return plan
    }
    /// Nil when it is not for Dustpaw to do.
    private nonisolated static func removal(_ one: Program, _ sizes: [String: Int], _ starter: Starter) -> Order? {
        let way = one.removal(starter)
        guard way.isOurs else { return nil }
        let isBinned = if case .trash = way { true } else { false }
        return Order(id: one.id, name: one.name, by: isBinned ? nil : one.installer?.rawValue, bytes: sizes[one.id], command: one.command, way: way, others: one.others, neededBy: one.neededBy)
    }

    // MARK: updating

    /// What can be updated in one go, and what can't.
    func update(_ programs: [Program], _ gear: [Gear]) { show(Self.late(programs, gear, ai.newest, ai.starter)) }

    nonisolated static func late(_ programs: [Program], _ gear: [Gear], _ newest: [String: Newest], _ starter: Starter) -> Plan {
        var plan = Plan(isUpdate: true)
        func add(_ order: Order) { if Newest.isBig(order.to ?? "", from: order.from ?? "") { plan.big.append(order) } else { plan.orders.append(order) } }
        for one in programs {
            guard let version = one.newer(newest) else { continue }
            let way = one.update(to: version, starter)
            if case .run = way { add(Order(id: one.id, name: one.name, by: one.installer?.rawValue, command: one.upgrade, way: way, from: one.version, to: version, news: one.news)) } else { plan.stays.append((one.name, "Open it to copy its command.")) }
        }
        for one in gear {
            guard let version = one.newer(newest) else { continue }
            let way = Way(one.upgrade, of: one.file, starter)
            if case .run = way { add(Order(id: one.id, name: one.name, by: Tool.claude.rawValue, command: one.upgrade, way: way, from: one.version, to: version)) } else { plan.stays.append((one.name, one.kind == .skill ? "Its Git repository has something new." : "Open it to copy its command.")) }
        }
        return plan
    }

    // MARK: one after the other

    /// The one at work ends first: half a tool is worse than a whole one.
    func stop() { if isRunning { isStopping = true } }

    func go(_ plan: Plan) async {
        guard !isRunning else { return }
        (isRunning, isStopping, self.plan) = (true, false, plan)
        steps = Dictionary(uniqueKeysWithValues: plan.orders.map { ($0.id, .waiting) })
        for order in plan.orders where !isStopping {
            guard case .run(let program, let words) = order.way else { continue }
            steps[order.id] = .going
            // Homebrew takes what came along, but only when something leaves.
            let (said, code) = await ai.starter.run(program, words, adding: plan.isUpdate ? [:] : ["HOMEBREW_AUTOREMOVE": "1"])
            // Read again from the disk: what an installer says is not a proof.
            let now = await now(order, isPlugin: order.by == Tool.claude.rawValue), by = order.by ?? "Its installer"
            if code != 0 { steps[order.id] = .failed(Self.reason(said) ?? "\(by) stopped with code \(code ?? -1).") }
            else if plan.isUpdate { steps[order.id] = now != nil && now! != order.from ? .done : .failed("\(by) says it is done, but it is still version \(order.from ?? "")." ) }
            else { steps[order.id] = now == nil ? .done : .failed("\(by) says it is done, but it is still there.") }
        }
        isRunning = false
        finish(plan)
        if steps.values.contains(.done) { await ai.renew() }
    }

    private func finish(_ plan: Plan) {
        let binned = isStopping ? [] : plan.orders.filter { if case .trash = $0.way { true } else { false } }
        let done = plan.orders.filter { steps[$0.id] == .done }, failed = plan.orders.contains { if case .failed = steps[$0.id] { true } else { false } }
        let all = done + binned, name = all.count == 1 ? "“\(all[0].name)”" : count(all.count, "tool"), verb = all.count == 1 ? "is" : "are"
        // In one go, with one way back.
        if !binned.isEmpty {
            let isMoved = trash.move(name, binned.flatMap { order -> [URL] in if case .trash(let items) = order.way { items } else { [] } },
                                     says: done.isEmpty ? "\(name) \(verb) in the Trash." : "\(name) are gone, \(binned.count == 1 ? "one" : "\(binned.count)") of them to the Trash.")
            for order in binned where isMoved { steps[order.id] = .done }
        } else if !failed, !done.isEmpty { trash.tell(plan.isUpdate ? "\(name) \(verb) up to date." : "\(name) \(verb) gone.") }
        if !failed { self.plan = nil }
    }

    /// From the first line that speaks of an error, or the last one.
    nonisolated static func reason(_ lines: [String]) -> String? {
        let lines = lines.map { $0.replacing(/\u{1B}\[[0-9;]*m/, with: "").trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let start = lines.firstIndex { $0.lowercased().contains("error") || $0.contains("ERR_") } ?? lines.indices.last
        return start.map { lines[$0...].prefix(3).joined(separator: "\n") }
    }

    /// Its version now, empty without one. Nil when it is gone.
    private func now(_ order: Order, isPlugin: Bool) async -> String? {
        let starter = ai.starter
        return await Task.detached {
            if isPlugin { Toolbox(home: starter.home).own().gear.first { $0.kind == .plugin && ($0.id == order.id || order.to != nil && $0.upgrade == order.command) }.map { $0.version ?? "" } }
            else { Programs(home: starter.home, root: starter.root).all().first { $0.id == order.id || order.to != nil && $0.upgrade == order.command }.map { $0.version ?? "" } }
        }.value
    }
}

extension Program {
    /// Where to read what a new version brings.
    var news: URL? {
        if let site { return URL(string: "https://github.com/\(site)/releases") }
        let page: String? = switch installer {
        case .homebrew: "https://formulae.brew.sh/formula/\(name)"
        case .npm, .pnpm, .bun: "https://www.npmjs.com/package/\(name)?activeTab=versions"
        case .uv, .pipx: "https://pypi.org/project/\(name)/#history"
        case .rust: "https://crates.io/crates/\(name)/versions"
        case .go, .pip, nil: nil
        }
        return isPrivate ? nil : page.flatMap(URL.init)
    }
}
