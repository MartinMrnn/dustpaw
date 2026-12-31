import Foundation

/// All there is to know before saying yes: a question, how it came here, why it can go, what goes and what stays.
struct Dossier: Equatable {
    struct Day: Equatable { let when: String, what: String }
    /// "14 copies of shop-app".
    let name: String
    let question: String
    /// Nil when several made them.
    let owner: Owner?
    /// Four dates at most, the last one is today.
    let story: [Day]
    let proofs: [String], goes: [String], stays: [String]
    /// What becomes of the conversations that took place in there.
    let talks: [String]
    /// Only the ones that can go, biggest first.
    let ones: [Leftover]
    var bytes: Int { ones.reduce(0) { $0 + $1.goes } }
    var kept: Int { ones.reduce(0) { $0 + $1.kept } }

    /// Nil when nothing in there can go.
    init?(_ all: [Leftover], now: Date = .now) {
        let ones = all.filter { $0.state == .unused }.sorted { ($0.bytes, $1.path) > ($1.bytes, $0.path) }
        guard let first = ones.first else { return nil }
        self.ones = ones
        let owners = Set(ones.map(\.owner)), sites = Set(ones.map(\.site)), n = ones.count, isOne = n == 1
        owner = owners.count == 1 ? first.owner : nil
        var who = "AI tools"
        if case .tool(let tool) = owner { who = tool.rawValue }
        let it = isOne ? "it" : "them", projects = Set(ones.map(\.root)).count
        switch first.kind {
        case .copy:
            name = "\(count(n, "copy")) of \(first.name)"
            question = "\(who) made \(all.count == 1 ? "a copy" : count(all.count, "copy")) of \(first.name). Remove \(n == all.count ? it : isOne ? "the one nobody uses" : "the \(n) nobody uses")?"
        case .project:
            name = first.name
            question = "\(first.name) is finished. Remove it from this Mac?"
        case .build:
            name = "Build files of \(projects == 1 ? first.name : count(projects, "project"))"
            question = "\(name). Remove \(it)?"
        case .temporary:
            name = count(n, "temporary folder")
            question = "\(who) left \(isOne ? "a temporary folder" : name). Remove \(it)?"
        }
        let removal = Removal(first.kind, isOne: first.kind == .build ? projects == 1 : isOne, project: first.name, site: sites.count == 1 ? first.site : nil, hasRepos: !ones.allSatisfy(\.repos.isEmpty),
                              talks: ones.reduce(into: [:]) { $0.merge($1.talks, uniquingKeysWith: +) })
        (proofs, talks) = (removal.why, removal.talks)
        goes = (first.kind == .build ? [Self.names(ones.map { ($0.path as NSString).lastPathComponent }) + "."] : []) + removal.goes
        let left = ones.flatMap(\.stays).map { ($0 as NSString).lastPathComponent }
        stays = removal.stays + (left.isEmpty ? [] : ["\(Self.names(left)), which exist\(Set(left).count == 1 ? "s" : "") only here."])
        story = (first.kind == .project ? [Day(when: Self.day(first.added, now), what: "It came to this Mac"), Day(when: Self.day(first.changed, now), what: "Last change")] : Self.days(ones, now)) + [Day(when: "Today", what: "Nothing uses \(it)")]
    }

    /// The most frequent first: "node_modules, .venv and 3 others".
    static func names(_ all: [String]) -> String {
        let names = Dictionary(grouping: all) { $0 }.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.map(\.key)
        return names.count > 3 ? names.prefix(2).joined(separator: ", ") + " and \(names.count - 2) others" : names.formatted(.list(type: .and).locale(english))
    }
    private static func day(_ date: Date, _ now: Date) -> String {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date), to: Calendar.current.startOfDay(for: now)).day ?? 0
        return days == 0 ? "Earlier today" : days < 7 ? date.formatted(.dateTime.weekday(.wide).locale(english)) : shortDay(date, now: now)
    }
    /// When they came: by day, or by month, or by year, as long as three dates tell it.
    private static func days(_ ones: [Leftover], _ now: Date) -> [Day] {
        let calendar = Calendar.current
        func groups(_ unit: Calendar.Component) -> [(Date, [Leftover])] { Dictionary(grouping: ones) { calendar.dateInterval(of: unit, for: $0.added)?.start ?? $0.added }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } }
        let unit = [Calendar.Component.day, .month].first { groups($0).count <= 3 } ?? .year
        var found = groups(unit)
        while found.count > 3 { let first = found.removeFirst(); found[0].1 += first.1 }
        return found.map { start, own in
            let size = brief(own.reduce(0) { $0 + $1.bytes })
            let when = unit == .day ? day(start, now) : unit == .month ? month(start) : start.formatted(.dateTime.year().locale(english))
            return Day(when: when, what: own[0].kind == .copy ? "\(count(own.count, "copy")), \(size)" : "\(count(own.count, "folder")), \(size)")
        }
    }
}

/// The disk the home folder is on.
struct Disk: Equatable, Sendable {
    let total: Int, free: Int
    init(total: Int, free: Int) { (self.total, self.free) = (total, free) }
    /// As the Finder counts it.
    init?(_ folder: URL) {
        guard let values = try? folder.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]), let total = values.volumeTotalCapacity, let free = values.volumeAvailableCapacityForImportantUsage, total > 0 else { return nil }
        (self.total, self.free) = (total, Int(free))
    }
}

extension Trash {
    /// Asks, looks at each one again, then moves what can still go.
    func ask(_ dossier: Dossier) {
        let plan = dossier.kept > 0 ? "\(brief(dossier.bytes)) goes, \(brief(dossier.kept)) stays where it is." : "\(brief(dossier.bytes)) goes."
        question = Question(name: dossier.name, risks: [plan] + dossier.talks) { [weak self] in Task { await self?.remove(dossier) } }
    }
    /// The same for one project of a list, or one copy. What nothing suggests to remove leaves whole, after a question that says what is lost.
    func ask(_ repo: Repo) async {
        if let one = ai.leftovers?.first(where: { $0.id == repo.id }), let dossier = Dossier([one]) { return ask(dossier) }
        let repos = Repos(home: ai.home), only = await repos.onlyHere(repo.folder)?.map { ($0 as NSString).lastPathComponent } ?? [], talks = Talks(ai.conversations ?? []).inside(repo.folder.path)
        let removal = Removal(repo.original == nil ? .project : .copy, isOne: true, project: repo.original, talks: Talks.count(talks))
        var lines = await repos.risks(of: repo).map(\.words)
        if !only.isEmpty { lines.append("\(Dossier.names(only)) exist\(Set(only).count == 1 ? "s" : "") only in this folder.") }
        lines.append(repo.original == nil ? removal.goes[0] : removal.stays[0])
        move(repo.name, [repo.folder], risks: lines + removal.talks)
    }
    func remove(_ dossier: Dossier) async {
        let still = await ai.again(dossier.ones).filter { $0.state == .unused }, items = still.flatMap(\.items), others = dossier.ones.count - still.count
        guard !items.isEmpty else { return refuse("Something changed in there in the meantime. Nothing moved.") }
        let isMoved = move(dossier.name, items, says: "\(brief(still.reduce(0) { $0 + $1.goes })) is in the Trash." + (others > 0 ? " \(others) changed in the meantime and stay\(others == 1 ? "s" : "") here." : ""))
        // What stays keeps its folder, but there is nothing left to decide.
        if isMoved { ai.forget(still) }
    }
}
