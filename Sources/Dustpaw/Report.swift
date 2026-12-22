import AppKit

/// What a finished run means, in plain words: grouped by use, sorted by risk. Kept in the history.
struct Report: Codable, Identifiable {
    enum Kind: String, Codable { case safe, notice, left, removed, kept, improvement, improved, yours, failed, aside, fine }
    struct Row: Codable { var name: String; var text: String; var contents = ""; var bytes = 0.0 }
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

    var canApply: Bool { isPreview && (action == .clean ? total != nil : count > 0) }
    func block(_ kind: Kind) -> Block? { blocks.first { $0.kind == kind } }

    /// The verdicts Mole can clean, for the user to pick from.
    var choices: [Block] { isPreview && action == .clean ? blocks.filter { $0.kind == .safe || $0.kind == .notice } : [] }

    /// `left` is what Mole did not finish, `kept` what the user chose to leave in place.
    init(_ run: Run, items: [Item] = [], left: [(item: Item, reason: String)] = [], kept: [Block] = []) {
        action = run.action; isPreview = run.isPreview
        total = run.total; bytes = run.totalBytes
        count = run.optimizations ?? 0
        sections = run.sections.count
        skippedApps = run.skippedApps; listPath = run.listPath
        blocks = (run.action == .clean ? Self.clean(run, items, left, kept) : Self.optimize(run)).filter { !$0.rows.isEmpty }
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
            guard let m = line.wholeMatch(of: /\[(.{19})\] \[clean run=[^\]]*\] (REMOVED|FAILED|SKIPPED) (.+?)(?: \(([^()]*)\))?/), m.1 >= start else { return nil }
            return (String(m.2), String(m.3), String(m.4 ?? ""))
        }
    }
    static func removed(_ log: String, since start: Date) -> [Item] {
        logged(log, since: start).filter { $0.verb == "REMOVED" }.map { Item(section: "", path: $0.path, bytes: Run.bytes(in: $0.note)) }
    }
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
        case .browsers: "Browsers"
        case .apps: "Apps"
        case .system: "macOS"
        case .logs: "Logs and crash reports"
        case .dev: "Developer tools"
        case .trash: "Trash"
        case .leftovers: "Deleted app leftovers"
        case .traces: "Recent history"
        case .other: "Other places"
        }
    }
    /// What changes once it is gone.
    var text: String {
        switch self {
        case .browsers: "Sites reload once. Bookmarks, tabs and passwords stay."
        case .apps: "Each app rebuilds what it needs. Your documents stay."
        case .system: "macOS rebuilds them on its own."
        case .logs: "Only useful to look into a past crash."
        case .dev: "Downloaded or compiled again: your next build takes longer."
        case .trash: "Emptied for good. Look inside first."
        case .leftovers: "Their settings are gone if you reinstall them."
        case .traces: "These lists start over."
        case .other: "Unusual place. Check the full list first."
        }
    }
    var hasEffect: Bool { ![.browsers, .apps, .system, .logs].contains(self) }

    /// First match wins.
    private static let known: [(part: String, category: Category, name: String)] = [
        ("/.Trash/", .trash, ""),
        ("sharedfilelist", .traces, "Recent files"), ("recentitems", .traces, "Recent files"), ("/Saved Application State", .traces, "Windows"),
        ("/.lesshst", .traces, "less history"), (".DS_Store", .traces, "Folder views"),
        ("/Logs/", .logs, ""), ("Crashpad", .logs, "Crash reports"), ("CrashReporter", .logs, "Crash reports"), ("DiagnosticReports", .logs, "Crash reports"), ("entryCrash", .logs, "Crash reports"),
        ("/Caches/Arc/", .browsers, "Arc"), ("/Application Support/Arc/", .browsers, "Arc"), ("company.thebrowser.dia", .browsers, "Dia"), ("company.thebrowser", .browsers, "Arc"),
        ("/Dia/", .browsers, "Dia"), ("Google/Chrome", .browsers, "Chrome"), ("/Firefox/", .browsers, "Firefox"), ("/Mozilla/", .browsers, "Firefox"), ("Safari", .browsers, "Safari"),
        ("BraveSoftware", .browsers, "Brave"), ("Microsoft Edge", .browsers, "Edge"), ("Vivaldi", .browsers, "Vivaldi"), ("com.operasoftware", .browsers, "Opera"), ("/Chromium/", .browsers, "Chromium"),
        ("/.npm/", .dev, "npm"), ("pnpm", .dev, "pnpm"), ("node-gyp", .dev, "Node"), ("ms-playwright", .dev, "Playwright"), ("/.next/", .dev, "Next.js"), ("ypeScript", .dev, "TypeScript"), ("ypescript", .dev, "TypeScript"),
        ("org.swift.swiftpm", .dev, "Swift"), ("/clang/", .dev, "Apple compiler"), ("Xcode", .dev, "Xcode"), ("CoreSimulator", .dev, "Simulators"), ("CocoaPods", .dev, "CocoaPods"),
        ("com.apple.python", .dev, "Python"), ("/pip/", .dev, "Python"), ("/uv/", .dev, "Python"), ("/.cargo/", .dev, "Rust"), ("go-build", .dev, "Go"), ("/.gradle", .dev, "Gradle"), ("Homebrew", .dev, "Homebrew"),
        ("ursor", .dev, "Cursor"), ("/.vscode", .dev, "VS Code"), ("/Application Support/Code/", .dev, "VS Code"), ("com.microsoft.VSCode", .dev, "VS Code"), ("JetBrains", .dev, "JetBrains"),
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
    /// The paths Mole must leave alone to clean only `kinds`, as few as possible: the highest folders that hold nothing to clean.
    /// Nil when Mole's list is no longer the one this report was made from.
    func protections(keepingAllBut kinds: Set<Kind>, list: String, home: String = NSHomeDirectory()) -> [String]? {
        func parent(_ path: String) -> String { (path as NSString).deletingLastPathComponent }
        func line(_ path: String) -> [String] { Array(sequence(first: path) { $0 == "/" ? nil : parent($0) }) }

        let counted = Item.preview(list)
        guard choices.allSatisfy({ block in abs(counted.filter { $0.kind == block.kind }.reduce(0) { $0 + $1.bytes } - block.bytes) < 1 }) else { return nil }
        let items = Item.preview(list, all: true)
        let taken = Set(items.filter { kinds.contains($0.kind) }.map(\.path)), above = Set(taken.flatMap(line))
        guard !taken.isEmpty else { return nil }

        var kept = items.filter { !kinds.contains($0.kind) }.map(\.path)
        if !kinds.contains(.notice) { kept += Category.effectFolders.map { "\(home)/\($0)" }.filter { !above.contains($0) && taken.isDisjoint(with: line($0)) } }
        return Set(kept.map { path in
            var path = path
            // Mole ignores a line with "..", and reads these signs as wildcards: protect the folder above instead.
            while path != "/", !above.contains(parent(path)) || path.contains(/\.\.|\/\/|[*?\[\]\\\p{Cc}]|\s$/) { path = parent(path) }
            return path
        }).sorted()
    }

    private static func clean(_ run: Run, _ items: [Item], _ left: [(item: Item, reason: String)], _ kept: [Block]) -> [Block] {
        var found: [Category: [String: Double]] = [:]
        for item in items {
            let (category, name) = Category.of(item)
            found[category, default: [:]][name, default: 0] += item.bytes
        }
        var rows = Category.allCases.compactMap { category -> (hasEffect: Bool, row: Row)? in
            guard let names = found[category] else { return nil }
            return (category.hasEffect, Row(name: category.name, text: category.text, contents: contents(names), bytes: names.values.reduce(0, +)))
        }.sorted { $0.row.bytes > $1.row.bytes }
        if rows.isEmpty, run.total != nil {
            // No list to read: Mole's own sections, and nothing is called safe.
            rows = run.sections.filter { $0.bytes > 0 }.map { (true, Row(name: label(section: $0.title), text: "Mole gave no details.", bytes: $0.bytes)) }
        }
        let yours = Block(kind: .yours, rows: run.steps.filter { $0.status == .review }.map { step in
            let known = reviews[step.name]
            return Row(name: known?.name ?? step.name, text: known?.text ?? "Mole would rather let you decide.", bytes: step.bytes)
        }.sorted { $0.bytes > $1.bytes })
        guard run.isPreview else { return [unfinished(left), Block(kind: .removed, rows: rows.map(\.row)), Block(kind: .kept, rows: kept.flatMap(\.rows).map { Row(name: $0.name, text: "", contents: $0.contents, bytes: $0.bytes) }), yours] }
        return [Block(kind: .safe, rows: rows.filter { !$0.hasEffect }.map(\.row)), Block(kind: .notice, rows: rows.filter(\.hasEffect).map(\.row)), yours]
    }

    /// One row per app and reason, the biggest first.
    private static func unfinished(_ left: [(item: Item, reason: String)]) -> Block {
        var sizes: [[String]: Double] = [:]
        for (item, reason) in left {
            let text = switch reason {
            case "removal timed out", "section time limit reached": "Mole ran out of time. Scan again to finish."
            case "live user cache": "In use during the cleanup. Quit the app, then scan again."
            case "auth required", "auth failed": "Needs an admin password."
            case "permission denied", "sip/mdm protected", "readonly filesystem": "macOS didn’t allow it."
            default: "Mole couldn’t delete it. Scan again to retry."
            }
            sizes[[readable(Category.of(item).name), text], default: 0] += item.bytes
        }
        return Block(kind: .left, rows: sizes.sorted { ($1.value, $0.key[0]) < ($0.value, $1.key[0]) }
            .map { Row(name: $0.key[0], text: $0.key[1], contents: $0.value > 0 ? "up to \(Dustpaw.bytes($0.value)) left" : "") })
    }

    /// The three biggest: "Chrome 3.56 GB, Safari 1.2 GB, Firefox 841.3 MB". Under a megabyte, the name is enough.
    private static func contents(_ names: [String: Double]) -> String {
        names.sorted { $0.value > $1.value }.prefix(3)
            .map { $0.value < 1e6 ? readable($0.key) : "\(readable($0.key)) \(Dustpaw.bytes($0.value))" }.joined(separator: ", ")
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
        "AI agent worktrees": ("AI agent worktrees", "May hold code that was never pushed."),
        "Docker Desktop data": ("Docker", "May hold your databases. Sort it out in Docker Desktop."),
        "Docker storage": ("Docker", "May hold your databases. Sort it out in Docker Desktop."),
        "OrbStack data": ("OrbStack", "May hold your databases. Sort it out in OrbStack."),
        "Build artifacts": ("Compiled projects", "A build brings them back. Run mo purge in a terminal."),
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
    /// Every task `mo optimize` knows, in plain words.
    static let tasks: [String: (name: String, text: String)] = [
        "Finder Cache Refresh": ("File previews", "Rebuilds Finder thumbnails and icons. Helps when some are blank or wrong."),
        "App State Cleanup": ("Saved windows", "Forgets windows left aside for more than 30 days."),
        "Broken Config Repair": ("App settings", "Removes unreadable settings files. The app goes back to its defaults."),
        "Network Cache Refresh": ("Website addresses", "Clears the internet address book. Helps when a site won’t open."),
        "Database Optimization": ("Mail, Safari and Messages", "Compacts their databases. No message is deleted."),
        "Prevent Finder .DS_Store": ("USB and network drives", "Finder stops leaving hidden .DS_Store files there. This setting stays."),
        "Legacy Overrides": ("Hidden settings", "Removes those left by old tools and restores the macOS ones."),
        "Network Stack Refresh": ("Network connection", "Resets the routes when the connection is down."),
        "Permission Repair": ("Folder access", "Repairs the permissions on your own files."),
        "Spotlight Optimization": ("Spotlight search", "Rebuilds the index. Search stays incomplete for 1 to 2 hours."),
        "Spotlight Orphan Rules": ("Search rules", "Removes the rules of deleted apps."),
        "Periodic Maintenance": ("macOS upkeep", "Runs the system’s regular upkeep."),
        "Shared File Lists": ("Finder favorites", "Repairs damaged favorites lists."),
        "Disk Health": ("Disk check", "Looks for errors on the disk."),
        "Login Items": ("Login items", "Spots missing apps that still try to open."),
        "Quarantine Database Cleanup": ("Download history", "Clears the list macOS keeps. Your files stay."),
        "Launch Agents Cleanup": ("Background programs", "Spots those whose app is gone."),
        "Notifications": ("Notifications", "Clears those older than 30 days."),
        "Usage Data": ("Usage data", "Clears what is older than 90 days."),
    ]

    private static func optimize(_ run: Run) -> [Block] {
        var sorted: [Kind: [Row]] = [:]

        for section in run.sections {
            let task = tasks[section.title] ?? (section.title, "")
            let text = section.steps.map(\.text).joined(separator: "\n")
            var kind = outcome(section, text)

            // Mole prints the same line whether old windows were removed or not: only its own count tells.
            if section.title == "App State Cleanup", kind == .fine, let n = run.optimizations,
               n > run.sections.count(where: { outcome($0, $0.steps.map(\.text).joined(separator: "\n")) == .improvement }) { kind = .improvement }
            if kind == .improvement, !run.isPreview { kind = .improved }
            sorted[kind, default: []].append(Row(name: task.name, text: kind == .aside || kind == .yours || kind == .failed ? reason(text) : task.text))
        }
        return [.improvement, .improved, .yours, .failed, .fine, .aside].map { Block(kind: $0, rows: sorted[$0] ?? []) }
    }

    /// Mole prints a sentence per task but no outcome: these are the words its script uses for each.
    private static func outcome(_ section: Run.Section, _ text: String) -> Kind {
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
