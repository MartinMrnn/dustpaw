import AppKit

/// What a finished run means, in plain words: grouped by use, sorted by risk. Kept in the history.
struct Report: Codable, Identifiable {
    enum Kind: String, Codable { case safe, notice, leftovers, left, undone, removed, binned, kept, improvement, improved, yours, failed, aside, fine, onDemand }
    /// "Chrome cache". `parts` are the names its paths were grouped under, or the path itself of what is the user's call.
    struct File: Codable, Identifiable, Sendable {
        var name: String; var bytes: Double; var parts: [String]
        /// Dustpaw may move it to the Trash. Never for what Mole deletes.
        var canGo: Bool?
        /// How many conversations took place in it, by the name of their tool.
        var talks: [String: Int]?
        var id: String { name }
    }
    /// One card. `files` is nil in a report of 1.4.2 or before, and empty when Mole gave no list.
    struct Row: Codable, Sendable {
        var name: String; var text: String; var contents = ""; var bytes = 0.0; var files: [File]?
        var canGo: Bool { files?.contains { $0.canGo == true } == true }
        var picks: [Pick] { (files ?? []).filter { !canGo || $0.canGo == true }.map { Pick(card: name, file: $0.name) } }
        /// The same card with only the files that pass.
        func only(_ isIn: (File) -> Bool) -> Row? {
            let files = (files ?? []).filter(isIn)
            return files.isEmpty ? nil : Row(name: name, text: "", bytes: files.reduce(0) { $0 + $1.bytes }, files: files)
        }
    }
    /// A file the user can tick.
    struct Pick: Hashable, Sendable { let card: String; let file: String }
    struct Block: Codable { var kind: Kind; var rows: [Row]; var bytes: Double { rows.reduce(0) { $0 + $1.bytes } } }

    var id = UUID()
    let action: Action
    let isPreview: Bool
    var date = Date()
    let blocks: [Block]
    /// Mole's own total, "23.87 GB", and the same in bytes.
    let total: String?
    let bytes: Double
    /// Settings to apply, or applied.
    let count: Int
    let sections: Int
    let skippedApps: String?
    let listPath: String?
    /// How long it took. Nil in a report of 1.4.2 or before: whatever is added must be optional, or the whole history is lost.
    var seconds: Double?
    /// Why it was cut short: empty when the user stopped it, else Mole's own words. Nil when it went to the end.
    var stop: String?

    var canApply: Bool {
        guard isPreview else { return false }
        // An older report does not say which files it holds.
        return action == .clean ? (total != nil && !choices.flatMap(\.rows).contains { $0.files == nil }) || own.contains(where: \.canGo) : count > 0
    }
    /// Only the user's own things went, to the Trash.
    var isWithoutMole: Bool { action == .clean && !isPreview && stop == nil && sections == 0 }
    func block(_ kind: Kind) -> Block? { blocks.first { $0.kind == kind } }

    /// The verdicts Mole can clean, for the user to pick from.
    var choices: [Block] { isPreview && action == .clean ? blocks.filter { $0.kind == .safe || $0.kind == .notice } : [] }

    /// Each file has its own checkbox. Without Mole's list, it is all or nothing.
    var isPickable: Bool { listPath != nil && !choices.isEmpty && choices.flatMap(\.rows).allSatisfy { $0.files?.isEmpty == false } }
    func picks(_ kind: Kind? = nil) -> Set<Pick> { Set(choices.filter { kind == nil || $0.kind == kind }.flatMap(\.rows).flatMap(\.picks)) }

    func canPick(_ row: Row, _ kind: Kind) -> Bool { kind == .yours || kind == .leftovers ? row.canGo : isPickable && (kind == .safe || kind == .notice) }

    /// Whether Mole has something to delete.
    func deletes(_ picks: Set<Pick>) -> Bool { !choices.isEmpty && (!isPickable || !picks.isDisjoint(with: self.picks())) }
    /// What Dustpaw moves itself, Mole does not touch it.
    var own: [Row] { (block(.leftovers)?.rows ?? []) + (block(.yours)?.rows ?? []) }
    /// What goes to the Trash.
    func binned(_ picks: Set<Pick>) -> [Row] { own.filter(\.canGo).compactMap { row in row.only { picks.contains(Pick(card: row.name, file: $0.name)) } } }
    /// What becomes of the conversations that took place in there.
    func talks(_ picks: Set<Pick>) -> [String] {
        let files = binned(picks).flatMap { $0.files ?? [] }
        let all = files.compactMap(\.talks).reduce(into: [Tool: Int]()) { all, own in for (name, n) in own { if let tool = Tool(rawValue: name) { all[tool, default: 0] += n } } }
        return Removal.talks(all, .copy, isOne: files.count == 1)
    }

    /// Everything ticked: what Mole deletes, by its own total when all of it goes, and what goes to the Trash.
    func amount(of picks: Set<Pick>) -> String {
        let bin = binned(picks).reduce(0) { $0 + $1.bytes }, kept = kept(without: picks)
        if kept.isEmpty, bin == 0, let total { return total }
        let found = kept.isEmpty && total != nil ? bytes : choices.reduce(0) { $0 + $1.bytes }
        return Dustpaw.bytes(found - kept.reduce(0) { $0 + $1.bytes } + bin)
    }
    /// The button that cleans.
    func call(_ picks: Set<Pick>) -> String {
        let hasBin = !binned(picks).isEmpty
        guard deletes(picks) else { return hasBin ? "Move \(amount(of: picks)) to Trash…" : "Nothing checked" }
        // The Trash frees nothing until it is emptied.
        return "\(hasBin ? "Clean" : "Free") \(amount(of: picks))…"
    }
    /// The cards, with only what stays in them.
    func kept(without picks: Set<Pick>) -> [Row] {
        guard isPickable else { return [] }
        return choices.flatMap(\.rows).compactMap { row in row.only { !picks.contains(Pick(card: row.name, file: $0.name)) } }.sorted { $0.bytes > $1.bytes }
    }

    /// `left` is what Mole did not finish, `undone` what it had no time to start, `kept` what the user chose to leave in place.
    /// `planned` is the preview a run comes from. `yours` comes with checkboxes, `binned` went to the Trash and `refused` had to stay.
    init(_ run: Run, items: [Item] = [], left: [(item: Item, reason: String)] = [], undone: [Item] = [], kept: [Row] = [], planned: Report? = nil, stop: String? = nil,
         leftovers: [Row] = [], yours: [Row]? = nil, binned: [Row] = [], refused: [Row] = []) {
        action = run.action; isPreview = run.isPreview
        // The user's own things that were not chosen.
        let chosen = Set((binned + refused).flatMap(\.picks))
        let waiting = yours ?? planned?.own.compactMap { row in row.canGo ? row.only { !chosen.contains(Pick(card: row.name, file: $0.name)) } : row } ?? Self.yours(run.steps)
        let blocks = (run.action == .clean ? Self.clean(run, items, left, undone, kept, binned, refused, leftovers, waiting) : Self.optimize(run, planned, isCut: stop != nil)).filter { !$0.rows.isEmpty }
        // A run cut short has no summary: count what is done.
        let freed = stop == nil || run.action == .optimize ? 0 : items.reduce(0) { $0 + $1.bytes }
        total = run.total ?? (freed > 0 ? Dustpaw.bytes(freed) : nil); bytes = run.total == nil ? freed : run.totalBytes
        count = blocks.first { $0.kind == (run.isPreview ? .improvement : .improved) }?.rows.count ?? 0
        sections = run.sections.count
        skippedApps = run.skippedApps; listPath = run.listPath
        self.blocks = blocks; self.stop = stop
        seconds = date.timeIntervalSince(run.started)
    }
}

// MARK: cleaning

/// One path Mole would delete, or deleted.
struct Item {
    let section: String, path: String, bytes: Double

    /// The list Mole writes after a preview. A path counted under another one is left out, so sizes add up to Mole's total.
    /// `all` keeps those paths too.
    static func preview(_ list: String, all: Bool = false) -> [Item] {
        var section = "", items: [Item] = []
        for line in list.split(separator: "\n") {
            if line.hasPrefix("=== ") { section = line.trimmingCharacters(in: ["=", " "]); continue }
            guard line.hasPrefix("/"), let cut = line.range(of: "  # ", options: .backwards), all || !line[cut.upperBound...].contains("counted under") else { continue }
            items.append(Item(section: section, path: String(line[..<cut.lowerBound]), bytes: Run.bytes(in: String(line[cut.upperBound...]))))
        }
        return items
    }

    /// The verdict this path falls under.
    var kind: Report.Kind { Category.of(self).category.hasEffect ? .notice : .safe }

    /// What one real run did, from Mole's log: `[2026-12-22 16:44:46] [clean run=…] REMOVED /path (15.2MB)`.
    /// After FAILED or SKIPPED, the brackets hold the reason.
    private static func logged(_ log: String, since start: Date) -> [(verb: String, path: String, note: String)] {
        let start = Mole.dates.string(from: start)
        return log.split(separator: "\n").compactMap { line in
            // The date first: years of older lines would take seconds to read whole.
            guard line.dropFirst().prefix(19) >= start, let m = line.wholeMatch(of: /\[.{19}\] \[clean run=[^\]]*\] (REMOVED|FAILED|SKIPPED) (.+?)(?: \(([^()]*)\))?/) else { return nil }
            return (String(m.1), String(m.2), String(m.3 ?? ""))
        }
    }
    /// Mole may empty a promised folder piece by piece: each piece counts for that folder.
    static func removed(_ log: String, since start: Date, of promised: [Item] = []) -> [Item] {
        let promised = Dictionary(promised.map { ($0.path, $0) }) { first, _ in first }
        return logged(log, since: start).filter { $0.verb == "REMOVED" }.map { line in
            let owner = above(line.path).lazy.compactMap { promised[$0] }.first
            return Item(section: owner?.section ?? "", path: owner?.path ?? line.path, bytes: Run.bytes(in: line.note))
        }
    }
    /// What the preview promised and is still there, after a run that was cut short.
    static func undone(_ log: String, since start: Date, of promised: [Item]) -> [Item] {
        let gone = Dictionary(logged(log, since: start).filter { $0.verb == "REMOVED" }.map { ($0.path, Run.bytes(in: $0.note)) }, uniquingKeysWith: +)
        return promised.compactMap { item in
            guard !above(item.path).contains(where: { gone[$0] != nil }) else { return nil }
            let inside = gone.reduce(0) { $1.key.hasPrefix(item.path + "/") ? $0 + $1.value : $0 }
            // Mole rounds each size: 2 % off is the whole folder.
            return inside > 0 && inside >= item.bytes * 0.98 ? nil : Item(section: item.section, path: item.path, bytes: item.bytes - inside)
        }
    }
    /// The path itself, then each folder that holds it.
    static func above(_ path: String) -> [String] { Array(sequence(first: path) { $0 == "/" || $0.isEmpty ? nil : ($0 as NSString).deletingLastPathComponent }) }
    /// What the preview promised and Mole did not finish, with Mole's reason. Mole only says it in its log.
    /// The size is the promised one: part of a folder may be gone.
    static func left(_ log: String, since start: Date, of promised: [Item]) -> [(item: Item, reason: String)] {
        let lines = logged(log, since: start), removed = Set(lines.filter { $0.verb == "REMOVED" }.map(\.path))
        var seen = Set<String>()
        return lines.compactMap { line in
            guard line.verb != "REMOVED", !removed.contains(line.path) else { return nil }
            let isFailure = line.verb == "FAILED"
            let inside = promised.filter { $0.path == line.path || (isFailure && $0.path.hasPrefix(line.path + "/")) }
            guard let owner = inside.first ?? promised.first(where: { isFailure && line.path.hasPrefix($0.path + "/") }), seen.insert(line.path).inserted else { return nil }
            return (Item(section: owner.section, path: line.path, bytes: inside.reduce(0) { $0 + $1.bytes }), line.note)
        }
    }
}

/// Groups by what the files are for, not by Mole's own sections: Arc's cache belongs with the browsers.
private enum Category: CaseIterable {
    case browsers, apps, system, logs, dev, trash, leftovers, traces, other

    var name: String {
        switch self {
        case .browsers: "Browser caches"
        case .apps: "App caches"
        case .system: "macOS caches"
        case .logs: "Logs and crash reports"
        case .dev: "Developer caches"
        case .trash: "Files in the Trash"
        case .leftovers: "Files of deleted apps"
        case .traces: "Recent items list"
        case .other: "Other files"
        }
    }
    /// What changes once it is gone.
    var text: String {
        switch self {
        case .browsers: "Saved copies of websites. Bookmarks, tabs and passwords stay."
        case .apps: "Temporary files. The apps recreate them when needed."
        case .system: "Temporary files. macOS recreates them when needed."
        case .logs: "Only useful to investigate a crash."
        case .dev: "Downloaded packages and build files. Your next build takes longer."
        case .trash: "Emptied for good. Look inside first."
        case .leftovers: "If you reinstall these apps, their old settings are gone."
        case .traces: "Clears the list and saved windows. The files stay."
        case .other: "Check the full list first."
        }
    }
    var hasEffect: Bool { ![.browsers, .apps, .system, .logs].contains(self) }

    /// What is deleted, never just the app's name: "Chrome cache", "Slack logs".
    func object(_ name: String) -> String {
        if ["Temporary files", "Crash reports"].contains(name) { return name }
        return switch self {
        case .browsers, .apps, .system, .dev: "\(name) cache"
        case .logs: "\(name) logs"
        case .trash, .leftovers, .traces, .other: name
        }
    }

    /// First match wins.
    private static let known: [(part: String, category: Category, name: String)] = [
        ("/.Trash/", .trash, ""),
        ("sharedfilelist", .traces, "Recent files"), ("recentitems", .traces, "Recent files"), ("/Saved Application State", .traces, "Saved windows"),
        ("/.lesshst", .traces, "less history"), (".DS_Store", .traces, "Folder views"),
        ("Crashpad", .logs, "Crash reports"), ("CrashReporter", .logs, "Crash reports"), ("DiagnosticReports", .logs, "Crash reports"), ("entryCrash", .logs, "Crash reports"), ("/Logs/", .logs, ""),
        ("/Caches/Arc/", .browsers, "Arc"), ("/Application Support/Arc/", .browsers, "Arc"), ("company.thebrowser.dia", .browsers, "Dia"), ("company.thebrowser", .browsers, "Arc"),
        ("/Dia/", .browsers, "Dia"), ("Google/Chrome", .browsers, "Chrome"), ("/Firefox/", .browsers, "Firefox"), ("/Mozilla/", .browsers, "Firefox"), ("Safari", .browsers, "Safari"),
        ("BraveSoftware", .browsers, "Brave"), ("Microsoft Edge", .browsers, "Edge"), ("Vivaldi", .browsers, "Vivaldi"), ("com.operasoftware", .browsers, "Opera"), ("/Chromium/", .browsers, "Chromium"),
        ("/.npm/", .dev, "npm"), ("pnpm", .dev, "pnpm"), ("node-gyp", .dev, "Node"), ("ms-playwright", .dev, "Playwright"), ("/.next/", .dev, "Next.js"), ("ypeScript", .dev, "TypeScript"), ("ypescript", .dev, "TypeScript"),
        ("org.swift.swiftpm", .dev, "Swift"), ("/clang/", .dev, "Apple compiler"), ("Xcode", .dev, "Xcode"), ("CoreSimulator", .dev, "Simulators"), ("CocoaPods", .dev, "CocoaPods"),
        ("com.apple.python", .dev, "Python"), ("/pip/", .dev, "Python"), ("/uv/", .dev, "Python"), ("/.cargo/", .dev, "Rust"), ("go-build", .dev, "Go"), ("/.gradle", .dev, "Gradle"), ("Homebrew", .dev, "Homebrew"),
        ("ursor", .dev, "Grok Build"), ("/.vscode", .dev, "VS Code"), ("/Application Support/Code/", .dev, "VS Code"), ("com.microsoft.VSCode", .dev, "VS Code"), ("JetBrains", .dev, "JetBrains"),
        ("ocker", .dev, "Docker"), ("odex", .dev, "Codex"), ("opilot", .dev, "Copilot"), ("claude-cli", .dev, "Claude Code"), ("vercel", .dev, "Vercel"), ("/gcloud/", .dev, "Google Cloud"), ("/.zcompdump", .dev, "Terminal"), ("/.cache/", .dev, "Tools"),
        ("GeoServices", .system, "Maps"), ("helpd", .system, "macOS Help"), ("parsecd", .system, "Siri Suggestions"), ("com.apple.", .system, ""), ("/Siri", .system, "Siri"), ("/PassKit/", .system, "Wallet"), ("/var/folders/", .system, "Temporary files"),
    ]

    /// In the home folder: what Mole cleans through another tool (brew, docker…) without listing it, or what an app closed since the analysis would add.
    static let effectFolders = [
        ".Trash", ".npm", ".cache", ".cargo", ".rustup", ".gradle", ".android", ".bun", ".docker", ".tart", ".conda", ".gem", ".composer", ".vscode", ".cursor", ".codex", "go",
        "Library/Developer", "Library/pnpm", "Library/Saved Application State", "Library/Containers/com.docker.docker",
        "Library/Application Support/Code", "Library/Application Support/Cursor", "Library/Application Support/JetBrains",
    ] + ["Homebrew", "CocoaPods", "Yarn", "pnpm", "pip", "composer", "go-build", "mise", "JetBrains", "ms-playwright", "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.openai.codex"].map { "Library/Caches/" + $0 }

    static func isKnown(_ name: String) -> Bool { known.contains { $0.name == name } }

    static func of(_ item: Item) -> (category: Category, name: String) {
        // Mole keeps the settings of deleted apps in a section of their own: that risk comes first.
        if item.section == "App leftovers" { return (.leftovers, folder(item.path)) }
        let path = item.path + "/"
        if let k = known.first(where: { path.contains($0.part) }) { return (k.category, k.name.isEmpty ? folder(item.path) : k.name) }
        return (path.contains("/Library/") ? .apps : .other, folder(item.path))
    }
    /// The folder that names the owner: `~/Library/Caches/com.figma.Desktop/x` gives `com.figma.Desktop`.
    private static func folder(_ path: String) -> String {
        if let m = path.firstMatch(of: /\/(?:Caches|Application Support|Containers|Group Containers|Logs|HTTPStorages|WebKit)\/([^\/]+)/) { return String(m.1) }
        return (path as NSString).lastPathComponent
    }
}

extension Report {
    /// Finds the file of the report a path belongs to.
    private func owner() -> (Item) -> Pick? {
        var files: [Pick: Pick] = [:]
        for row in choices.flatMap(\.rows) { for file in row.files ?? [] { for part in file.parts { files[Pick(card: row.name, file: part)] = Pick(card: row.name, file: file.name) } } }
        return { item in let (category, part) = Category.of(item); return files[Pick(card: category.name, file: part)] }
    }
    /// The same paths, under the file the user ticked.
    func owned(_ items: [Item]) -> [Pick: [Item]] {
        let owner = owner()
        return Dictionary(grouping: items.compactMap { item in owner(item).map { ($0, item) } }) { $0.0 }.mapValues { $0.map(\.1) }
    }
    /// Where each line is on the disk, the heaviest first. Nothing is looked at there: macOS could ask for access.
    func places(isPending: Bool) -> [Pick: [String]] {
        var places = Dictionary(own.flatMap { row in (row.files ?? []).map { (Pick(card: row.name, file: $0.name), $0.parts.filter { $0.hasPrefix("/") }) } }) { first, _ in first }.filter { !$0.value.isEmpty }
        guard isPending, let listPath, let list = try? String(contentsOfFile: listPath, encoding: .utf8) else { return places }
        places.merge(owned(Item.preview(list)).mapValues { items in items.sorted { $0.bytes > $1.bytes }.map(\.path) }) { first, _ in first }
        return places
    }
    /// What Mole is about to delete.
    func promised(_ picks: Set<Pick>, list: String) -> [Item] {
        let owner = owner()
        return Item.preview(list).filter { item in !isPickable || owner(item).map(picks.contains) == true }
    }

    /// The paths Mole must leave alone to clean only `picks`, as few as possible: the highest folders that hold nothing to clean.
    /// Nil when Mole's list is no longer the one this report was made from.
    func protections(keepingAllBut picks: Set<Pick>, list: String, home: String = NSHomeDirectory()) -> [String]? {
        func parent(_ path: String) -> String { (path as NSString).deletingLastPathComponent }

        let owner = owner(), counted = Item.preview(list)
        var sizes: [Pick: Double] = [:]
        for item in counted {
            guard let pick = owner(item) else { return nil }
            sizes[pick, default: 0] += item.bytes
        }
        guard choices.flatMap(\.rows).allSatisfy({ row in row.files?.allSatisfy { abs((sizes[Pick(card: row.name, file: $0.name)] ?? -1) - $0.bytes) < 1 } == true }) else { return nil }

        // Mole keeps a whole folder for one protected path inside: that path goes with the folder it is counted in.
        let folders = Dictionary(counted.map { ($0.path, $0) }) { first, _ in first }
        var taken = Set<String>(), kept: [String] = []
        for item in Item.preview(list, all: true) {
            let pick = owner(Item.above(item.path).lazy.compactMap { folders[$0] }.first ?? item)
            if let pick, picks.contains(pick) { taken.insert(item.path) } else { kept.append(item.path) }
        }
        guard !taken.isEmpty else { return nil }

        let above = Set(taken.flatMap(Item.above)), effects = self.picks(.notice)
        if effects.isEmpty || !effects.isSubset(of: picks) {
            kept += Category.effectFolders.map { "\(home)/\($0)" }.filter { !above.contains($0) && taken.isDisjoint(with: Item.above($0)) }
        }
        return Set(kept.map { path in
            var path = path
            // Mole ignores a line with "..", and reads these signs as wildcards: protect the folder above instead.
            while path != "/", !above.contains(parent(path)) || path.contains(/\.\.|\/\/|[*?\[\]\\\p{Cc}]|\s$/) { path = parent(path) }
            return path
        }).sorted()
    }

    /// One card per use, and one file per app in it, the heaviest first.
    private static func cards(_ items: [Item]) -> [(hasEffect: Bool, row: Row)] {
        var sizes: [Category: [String: Double]] = [:]
        for item in items {
            let (category, part) = Category.of(item)
            sizes[category, default: [:]][part, default: 0] += item.bytes
        }
        return Category.allCases.compactMap { category -> (hasEffect: Bool, row: Row)? in
            guard let parts = sizes[category] else { return nil }
            let files = Dictionary(grouping: parts.keys) { category.object(readable($0)) }
                .map { File(name: $0, bytes: $1.reduce(0) { $0 + parts[$1]! }, parts: $1.sorted()) }.sorted { ($1.bytes, $0.name) < ($0.bytes, $1.name) }
            return (category.hasEffect, Row(name: category.name, text: category.text, bytes: files.reduce(0) { $0 + $1.bytes }, files: files))
        }.sorted { $0.row.bytes > $1.row.bytes }
    }

    private static func clean(_ run: Run, _ items: [Item], _ left: [(item: Item, reason: String)], _ undone: [Item], _ kept: [Row], _ binned: [Row], _ refused: [Row], _ leftovers: [Row], _ yours: [Row]) -> [Block] {
        var rows = cards(items)
        if rows.isEmpty, run.total != nil {
            // No list to read: Mole's own sections, and nothing is called safe.
            rows = run.sections.filter { $0.bytes > 0 }.map { (true, Row(name: label(section: $0.title), text: "", bytes: $0.bytes, files: [])) }
        }
        guard run.isPreview else { return [unfinished(left), Block(kind: .removed, rows: rows.map(\.row)), Block(kind: .binned, rows: binned.sorted { $0.bytes > $1.bytes }), Block(kind: .undone, rows: refused + cards(undone).compactMap { $0.row.only { _ in true } }), Block(kind: .kept, rows: (kept + yours).sorted { ($1.bytes, $0.name) < ($0.bytes, $1.name) })] }
        return [Block(kind: .safe, rows: rows.filter { !$0.hasEffect }.map(\.row)), Block(kind: .notice, rows: rows.filter(\.hasEffect).map(\.row)), Block(kind: .leftovers, rows: leftovers), Block(kind: .yours, rows: yours)]
    }

    /// What Mole finds but never deletes. One card per name: it prints a line for each project that holds worktrees.
    static func yours(_ steps: [Run.Step]) -> [Row] {
        Dictionary(grouping: steps.filter { $0.status == .review }) { reviews[$0.name]?.name ?? $0.name }.map { name, steps in
            let files = Dictionary(grouping: steps) { steps.count > 1 ? $0.owner ?? name : name }
                .map { File(name: $0, bytes: $1.reduce(0) { $0 + $1.bytes }, parts: $1.compactMap(\.path)) }.sorted { ($1.bytes, $0.name) < ($0.bytes, $1.name) }
            return Row(name: name, text: reviews[steps[0].name]?.text ?? "", bytes: steps.reduce(0) { $0 + $1.bytes }, files: files)
        }.sorted { ($1.bytes, $0.name) < ($0.bytes, $1.name) }
    }

    /// A line of the scan, named as the thing it found.
    static func name(of step: Run.Step) -> String { step.name == "Trash" ? "Files in the Trash" : step.status == .review ? reviews[step.name]?.name ?? step.name : step.name }

    /// One row per app and reason, the biggest first.
    private static func unfinished(_ left: [(item: Item, reason: String)]) -> Block {
        var sizes: [[String]: (bytes: Double, part: String)] = [:]
        for (item, reason) in left {
            let text = switch reason {
            case "removal timed out", "section time limit reached": "Mole ran out of time. Scan again to finish."
            case "live user cache": "In use during the cleanup. Quit the app, then scan again."
            case "auth required", "auth failed": "Needs an admin password."
            case "permission denied", "sip/mdm protected", "readonly filesystem": "macOS didn’t allow it."
            default: "Mole couldn’t delete it. Scan again to retry."
            }
            let (category, part) = Category.of(item)
            sizes[[category.object(readable(part)), text], default: (0, part)].bytes += item.bytes
        }
        return Block(kind: .left, rows: sizes.sorted { ($1.value.bytes, $0.key[0]) < ($0.value.bytes, $1.key[0]) }
            .map { Row(name: $0.key[0], text: $0.key[1], contents: $0.value.bytes > 0 ? "up to \(Dustpaw.bytes($0.value.bytes)) left" : "", files: [File(name: $0.key[0], bytes: 0, parts: [$0.value.part])]) })
    }

    /// "com.figma.Desktop" → "Figma" when the app is installed, else its last word.
    private static func readable(_ name: String) -> String {
        if Category.isKnown(name) { return name }
        if name.wholeMatch(of: /[0-9a-f]{16,}/) != nil { return "Temporary files" }
        let id = name.replacing(/(?:\.ShipIt|-updater|\.savedState)$/, with: "")
        guard id.contains(".") else { return id.prefix(1).uppercased() + id.dropFirst() }
        // A file's own name, not an app's identifier.
        guard id.wholeMatch(of: /[\w-]+(?:\.[\w-]+){2,}/) != nil else { return id }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return app.deletingPathExtension().lastPathComponent }
        return id.split(separator: ".").last.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? id
    }

    /// What Mole finds but never deletes.
    private static let reviews: [String: (name: String, text: String)] = [
        "AI agent worktrees": ("AI agent worktrees", "May hold changes that were never committed."),
        "Docker Desktop data": ("Docker data", "Images, containers and volumes. May hold your databases."),
        "Docker storage": ("Docker data", "Images, containers and volumes. Quit Docker and scan again to include them."),
        "OrbStack data": ("OrbStack data", "Images, containers and volumes. May hold your databases."),
        "Build artifacts": ("Build files", "Your tools download or make them again."),
        "Codex runtimes": ("Codex runtimes", "Codex may still use them."),
        "iOS backups": ("iPhone backups", "Maybe the only copy of your phone."),
        "Mail data": ("Mail", "Your messages. Sort them out in Mail."),
        "Mail downloads": ("Mail attachments", "Make sure you no longer need them."),
        "Xcode archives": ("Xcode archives", "The released versions of your apps."),
        "Xcode DerivedData": ("Xcode builds", "The next build brings them back."),
        "Simulator data": ("iPhone simulators", "Hold your test apps and data."),
        "macOS installer": ("macOS installer", "You can download it again."),
        "LM Studio models": ("LM Studio models", "Slow to download again."),
        "pnpm store": ("pnpm packages", "Shared between your projects."),
    ]
}

// MARK: optimising

extension Report {
    /// Every task `mo optimize` knows, in plain words and in its own order.
    static let tasks = Dictionary(uniqueKeysWithValues: order.map { ($0.key, $0.value) })
    static let order: KeyValuePairs<String, (name: String, text: String)> = [
        "Finder Cache Refresh": ("File previews", "Fixes blank or wrong icons in the Finder."),
        "App State Cleanup": ("Saved windows", "Clears saved windows older than 30 days."),
        "Broken Config Repair": ("App settings", "Removes unreadable settings files. The app goes back to its defaults."),
        "Network Cache Refresh": ("Website addresses", "Helps when a site won’t open."),
        "Database Optimization": ("Mail, Safari and Messages", "Makes their databases smaller. No message is deleted."),
        "Prevent Finder .DS_Store": ("USB and network drives", "Stops the Finder from leaving hidden files on them."),
        "Legacy Overrides": ("Hidden settings", "Removes settings left by old tools."),
        "Network Stack Refresh": ("Network connection", "Helps when the connection is down."),
        "Permission Repair": ("Folder access", "Repairs the permissions on your own files."),
        "Spotlight Optimization": ("Spotlight search", "Rebuilds the index. Search stays incomplete for 1 to 2 hours."),
        "Spotlight Orphan Rules": ("Search rules", "Removes the rules of deleted apps."),
        "Periodic Maintenance": ("macOS upkeep", "Runs macOS’s own maintenance."),
        "Shared File Lists": ("Finder favorites", "Repairs damaged favorites lists."),
        "Disk Health": ("Disk check", "Looks for errors on the disk."),
        "Login Items": ("Login items", "Finds deleted apps that still try to open."),
        "Quarantine Database Cleanup": ("Download history", "Clears the list macOS keeps. Your files stay."),
        "Launch Agents Cleanup": ("Background programs", "Finds those left by deleted apps."),
        "Notifications": ("Notifications", "Clears those older than 30 days."),
        "Usage Data": ("Usage data", "Clears what is older than 90 days."),
    ]

    private static func optimize(_ run: Run, _ planned: Report?, isCut: Bool) -> [Block] {
        var sorted: [Kind: [Row]] = [:]

        // Cut short, the last one has started and said nothing: that is not a good result.
        for section in run.sections where !isCut || !section.steps.isEmpty {
            let task = tasks[section.title] ?? (section.title, "")
            let text = section.steps.map(\.text).joined(separator: "\n")
            var kind = outcome(section, isPreview: run.isPreview)

            // Mole prints the same line whether old windows were removed or not: only its own count tells.
            if section.title == "App State Cleanup", kind == .fine, let n = run.optimizations,
               n > run.sections.count(where: { said($0) == .improvement }) { kind = .improvement }
            if kind == .improvement, !run.isPreview { kind = .improved }
            let isLocked = kind == .aside && said(section) == .improvement
            sorted[kind, default: []].append(Row(name: task.name, text: isLocked ? "Needs an admin password." : kind == .aside || kind == .yours || kind == .failed ? reason(text) : kind == .onDemand && !run.isPreview ? "Refreshed with the rest." : task.text))
        }
        if isCut {
            let done = [.improved, .failed].flatMap { sorted[$0] ?? [] }.map(\.name)
            sorted[.undone] = planned?.block(.improvement)?.rows.filter { !done.contains($0.name) }
        }
        return [.improvement, .improved, .undone, .yours, .failed, .fine, .onDemand, .aside].map { Block(kind: $0, rows: sorted[$0] ?? []) }
    }

    /// Announced by Mole's preview, then skipped: Dustpaw never gives it the admin password.
    private static let locked: Set = ["Network Cache Refresh", "Network Stack Refresh", "Permission Repair", "Spotlight Optimization", "Periodic Maintenance"]

    /// What Mole said, minus what it announces without being able to do it, or without looking whether it is needed.
    static func outcome(_ section: Run.Section, isPreview: Bool) -> Kind {
        let kind = said(section)
        guard kind == .improvement else { return kind }
        return section.title == "Finder Cache Refresh" ? .onDemand : isPreview && locked.contains(section.title) ? .aside : kind
    }

    /// Mole prints a sentence per task but no outcome: these are the words its script uses for each.
    private static func said(_ section: Run.Section) -> Kind {
        let text = section.steps.map(\.text).joined(separator: "\n")
        if text.contains(/missing program|[Bb]roken login item|Disk issues/) { return .yours }
        if section.steps.contains(where: { $0.status == .skipped && $0.text.contains(/[Ff]ailed|incomplete|[Tt]imed out|Could not|not recognized/) }) { return .failed }
        if text.contains(/refreshed|rebuilt|rebuild started|[Rr]epaired|Removed|Would remove|cleared|cleaned \(was|triggered|Optimized \d|prevention enabled/) { return .improvement }
        if text.contains(/[Ss]kip|disabled/) || section.steps.contains(where: { $0.status == .skipped || $0.status == .unavailable }) { return .aside }
        return .fine
    }

    private static func reason(_ text: String) -> String {
        if let m = text.firstMatch(of: /Close these apps before database optimization: (.+)/) { return "Quit \(m.1), then check again." }
        if let m = text.firstMatch(of: /Broken login item: (.+) \(app not found\)/) { return "\(m.1) is gone. Remove it in Settings, General, Login Items." }
        if text.contains("missing program") { return "A program is gone but macOS still tries to start it." }
        if text.contains("Disk issues") { return "Errors found. Open Disk Utility, then First Aid." }
        if text.contains("VPN") { return "Your VPN is on." }
        if text.contains(/admin access|requires sudo/) { return "Needs an admin password." }
        if text.contains("not available on this macOS") { return "No longer exists on your macOS." }
        if text.contains("Full Disk Access") { return "Needs Full Disk Access." }
        if text.contains(/[Tt]imed out/) { return "macOS didn’t answer in time." }
        if text.contains("Disk verify skipped") { return "Mole doesn’t do it by default." }
        return "Not checked this time."
    }
}
