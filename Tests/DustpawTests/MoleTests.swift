import AppKit
import Foundation
import Testing
@testable import Dustpaw

private func run(_ action: Action, _ text: String, isPreview: Bool = true) -> Run {
    var run = Run(action: action, isPreview: isPreview)
    text.split(separator: "\n", omittingEmptySubsequences: false).forEach { run.ingest(String($0)) }
    return run
}

@Test func cleanPreview() {
    let r = run(.clean, """
    Clean Your Mac
    ◎ System caches need sudo, run sudo -v && mo clean --dry-run for full preview
    ➤ User essentials
      ○ User app cache · 50 items, 8.93GB dry
      ◎ Trash · skipped, grant Full Disk Access to your terminal
    ➤ Browsers
      ○ Arc Service Worker, would clean 2.99GB, 1 protected
      ◎ Dia Application Support cache · skipped (Dia running)
      ○ npm cache · would clean
    ➤ Cloud & Office
      ✓ Nothing to clean
    ➤ Large files
      ⊙ Build artifacts · 2 dirs, 1.56GB · mo purge
    ======================================================================
    Dry run complete - no changes made
    Potential space: 23.87GB · 1410 items
    Skipped in this preview · Antigravity, Claude
    ======================================================================
    """)
    #expect(r.sections.map(\.title) == ["User essentials", "Browsers", "Cloud & Office", "Large files"])
    #expect(r.total == "23.87\u{00A0}GB")
    #expect(r.skippedApps == "Antigravity, Claude")
    #expect(r.isComplete)
    #expect(r.totalBytes == 23.87e9)
    let s = r.steps
    #expect(s.map(\.name) == ["User app cache", "Trash", "Arc Service Worker", "Dia Application Support cache", "npm cache", "Nothing to clean", "Build artifacts"])
    #expect(s.map(\.status) == [.done, .skipped, .done, .skipped, .done, .done, .review])
    #expect(r.sections[1].bytes == 2.99e9)
}

private let list = """
# Mole Cleanup Preview
=== User essentials ===
/Users/me/Library/Caches/Arc  # 7.14GB
/Users/me/Library/Caches/org.swift.swiftpm  # 147.8MB
/Users/me/Library/Caches/com.apple.helpd  # 47.1MB
/Users/me/.Trash/photo (1).jpg  # 2MB
/Users/me/Library/Logs/Claude  # 61.2MB
=== Browsers ===
/Users/me/Library/Caches/Google/Chrome/Default  # 1.42GB
=== Developer tools ===
/Users/me/Library/Caches/org.swift.swiftpm/artifacts  # 147.6MB, counted under /Users/me/Library/Caches/org.swift.swiftpm
/Users/me/.npm/_cacache  # 2.00GB
=== App leftovers ===
/Users/me/Library/Application Support/Arc/old  # 5MB
/opt/strange  # 1MB
# Potential cleanup: 10.82GB
"""

@Test func cleanReportSortsByRisk() throws {
    let r = Report(run(.clean, "➤ Large files\n  ⊙ AI agent worktrees · 2.11GB · my-project · ~/dev\n=====\nPotential space: 10.82GB\n====="), items: Item.preview(list))
    #expect(r.canApply)
    #expect(r.block(.safe)?.rows.map(\.name) == ["Browser caches", "Logs and crash reports", "macOS caches"])
    // A file says what it is: a cache goes, never the app.
    #expect(r.block(.safe)?.rows.map { $0.files?.map(\.name) } == [["Arc cache", "Chrome cache"], ["Claude logs"], ["macOS Help cache"]])
    // Anything lost for good, or in a place we do not know, is never called safe. A deleted app's settings neither, whatever the path.
    #expect(r.block(.notice)?.rows.map(\.name) == ["Developer caches", "Files of deleted apps", "Files in the Trash"])
    #expect(r.block(.notice)?.rows.map { $0.files?.map(\.name) } == [["npm cache", "Swift cache"], ["Arc", "Strange"], ["photo (1).jpg"]])
    #expect(r.block(.yours)?.rows.map(\.name) == ["AI agent worktrees"])
    // Paths counted twice by Mole are counted once.
    #expect(abs((r.block(.notice)?.rows.first?.bytes ?? 0) - 2147.8e6) < 1)
    #expect(try JSONDecoder().decode(Report.self, from: JSONEncoder().encode(r)).blocks.count == 3)
    #expect(Report(run(.clean, "=====\nPotential space: 1GB\n====="), items: Item.preview("=== X ===\n/opt/strange  # 1GB")).block(.notice)?.rows.map(\.name) == ["Other files"])
}

private func scan(_ list: String) -> Report { Report(run(.clean, "=====\nPotential space: 10.82GB\nDetailed file list: /x\n====="), items: Item.preview(list)) }

@Test func cleaningOneVerdictProtectsTheOther() throws {
    let r = scan(list)
    func covers(_ rules: [String], _ path: String) -> Bool { rules.contains { path == $0 || path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/") } }
    let safe = ["Library/Caches/Arc", "Library/Caches/com.apple.helpd", "Library/Logs/Claude", "Library/Caches/Google/Chrome/Default"].map { "/Users/me/" + $0 }
    let notice = ["Library/Caches/org.swift.swiftpm", ".Trash/photo (1).jpg", ".npm/_cacache", "Library/Application Support/Arc/old"].map { "/Users/me/" + $0 } + ["/opt/strange"]

    let rules = try #require(r.protections(keepingAllBut: r.picks(.safe), list: list, home: "/Users/me"))
    #expect(notice.allSatisfy { covers(rules, $0) } && !safe.contains { covers(rules, $0) })
    // The whole folder, so that what npm adds in the meantime is kept too. Homebrew cleans without giving a path.
    #expect(rules.contains("/Users/me/.npm") && rules.contains("/Users/me/Library/Caches/Homebrew"))
    let others = try #require(r.protections(keepingAllBut: r.picks(.notice), list: list, home: "/Users/me"))
    #expect(safe.allSatisfy { covers(others, $0) } && !notice.contains { covers(others, $0) })

    // Mole skips a line with "..", and reads * as a wildcard: the folder above is protected instead.
    let odd = "=== X ===\n/Users/me/Library/Caches/Arc  # 1MB\n/Users/me/.npm/a..b/c  # 1MB\n/Users/me/dev/*x/y  # 1MB"
    #expect(try #require(scan(odd).protections(keepingAllBut: scan(odd).picks(.safe), list: odd, home: "/nowhere")).filter { $0.hasPrefix("/Users") } == ["/Users/me/.npm", "/Users/me/dev"])
    // Another list than the report's: refuse.
    #expect(r.protections(keepingAllBut: r.picks(.safe), list: list.replacing("2.00GB", with: "1.00GB"), home: "/Users/me") == nil)
}

/// Mole keeps a whole path when a protected one is above it, or inside it.
private func covers(_ rules: [String], _ path: String) -> Bool { rules.contains { path == $0 || path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/") } }

@Test func eachFileIsKeptOnItsOwn() throws {
    let r = scan(list)
    let rules = try #require(r.protections(keepingAllBut: r.picks(.safe).filter { $0.file != "Chrome cache" }, list: list, home: "/Users/me"))
    #expect(rules.contains("/Users/me/Library/Caches/Google") && !covers(rules, "/Users/me/Library/Caches/Arc"))
    // What brew and docker would clean without naming it stays too.
    #expect(covers(rules, "/Users/me/Library/Caches/Homebrew") && covers(rules, "/Users/me/Library/Containers/com.docker.docker"))
    // One file with a side effect: the others of the same card stay.
    let npm = try #require(r.protections(keepingAllBut: [.init(card: "Developer caches", file: "npm cache")], list: list, home: "/Users/me"))
    #expect(!covers(npm, "/Users/me/.npm/_cacache") && covers(npm, "/Users/me/Library/Caches/org.swift.swiftpm") && npm.contains("/Users/me/.cargo"))
    #expect(r.protections(keepingAllBut: [], list: list, home: "/Users/me") == nil)
    // A path the report does not know.
    #expect(r.protections(keepingAllBut: r.picks(.safe), list: list + "\n/Users/me/Library/Caches/New  # 0B", home: "/Users/me") == nil)
}

/// Otherwise the crash reports, left unticked, would keep the whole folder.
@Test func aPathInsideACountedFolderFollowsIt() throws {
    let nested = "=== X ===\n/Users/me/Library/Caches/Figma  # 10MB\n/Users/me/Library/Caches/Figma/Crashpad  # 1MB, counted under /Users/me/Library/Caches/Figma\n/Users/me/Library/Logs/Slack  # 1MB"
    let rules = try #require(scan(nested).protections(keepingAllBut: [.init(card: "App caches", file: "Figma cache")], list: nested, home: "/nowhere"))
    #expect(!covers(rules, "/Users/me/Library/Caches/Figma") && covers(rules, "/Users/me/Library/Logs/Slack"))
}

/// Mole prints a line per folder: one card, and one file per project in it.
@Test func worktreesShareACard() {
    let lines = [("web", ".claude"), ("notes", ".claude"), ("web", ".codex")].map { "  ⊙ AI agent worktrees · 1GB · \($0) · ~/dev/\($0)/\($1)/worktrees\n" }.joined()
    let row = Report(run(.clean, "➤ Large files\n" + lines + "=====\nPotential space: 1GB\n====="), items: Item.preview(list)).block(.yours)?.rows.first
    #expect(row?.bytes == 3e9 && row?.files?.map(\.name) == ["web", "notes"])
    #expect(row?.files?.first?.parts == ["~/dev/web/.claude/worktrees", "~/dev/web/.codex/worktrees"].map { NSString(string: $0).expandingTildeInPath })
}

@Test func theAmountFollowsTheTicks() {
    let r = scan(list), all = r.picks()
    #expect(r.isPickable && all.count == 9)
    #expect(r.amount(of: all) == "10.82\u{00A0}GB")
    #expect(r.amount(of: [.init(card: "Browser caches", file: "Chrome cache")]) == "1.42\u{00A0}GB")
    #expect(r.kept(without: r.picks(.safe).filter { $0.file != "Chrome cache" }).map(\.name) == ["Developer caches", "Browser caches", "Files of deleted apps", "Files in the Trash"])
    #expect(r.kept(without: all.filter { $0.file != "Chrome cache" }).map { [$0.bytes, Double($0.files?.count ?? 0)] } == [[1.42e9, 1]])
    // Mole gave no list: all or nothing.
    let blind = Report(run(.clean, "➤ Browsers\n  ○ Chrome cache · 3.56GB dry\n=====\nPotential space: 3.56GB\n====="))
    #expect(blind.canApply && !blind.isPickable && blind.amount(of: []) == "3.56\u{00A0}GB")
    // With something of the user's: Mole's total, and what goes to the Trash.
    let docker = Report.Row(name: "Docker data", text: "", bytes: 1e9, files: [.init(name: "Docker data", bytes: 1e9, parts: [], canGo: true)])
    let both = Report(run(.clean, "➤ Browsers\n  ○ Chrome cache · 3.56GB dry\n=====\nPotential space: 3.56GB\n====="), yours: [docker])
    #expect(!both.isPickable && both.amount(of: []) == "3.56\u{00A0}GB" && both.amount(of: Set(docker.picks)) == "4.56\u{00A0}GB")
}

/// Written by 1.4.2: it opens, and cannot be applied since it does not say which files it holds.
@Test func olderReportsStillOpen() throws {
    let json = #"[{"id":"6F1B1C0E-0000-4000-8000-000000000001","action":"clean","isPreview":true,"date":0,"blocks":[{"kind":"safe","rows":[{"name":"Browsers","text":"","contents":"Arc 1 GB","bytes":1000000000}]}],"total":"1 GB","bytes":1000000000,"count":0,"sections":14}]"#
    let r = try #require(JSONDecoder().decode([Report].self, from: Data(json.utf8)).first)
    #expect(r.block(.safe)?.rows.first?.name == "Browsers" && !r.canApply && !r.isPickable)
}

@Test func theUsersOwnListComesBack() async throws {
    let files = FileManager.default, folder = files.temporaryDirectory.appending(path: "dustpaw-\(UUID())")
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: folder) }
    let file = folder.appending(path: "whitelist"), real = folder.appending(path: "dotfiles"), shield = Shield(folder: folder)
    func text() -> String? { try? String(contentsOf: file, encoding: .utf8) }

    // No list: Mole's defaults are written down, and nothing stays afterwards.
    if Mole.executable != nil {
        try await shield.raise(["/keep"])
        #expect(text()?.contains("/Library/Caches/JetBrains*\n") == true && text()?.contains("DS_STORE\n/keep\n") == true)
        shield.lower()
        #expect(try files.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
    // A linked list stays a link, with the same content. Raising twice, as after a crash, does not lose it.
    try "~/mine".write(to: real, atomically: true, encoding: .utf8)
    try files.createSymbolicLink(at: file, withDestinationURL: real)
    try await shield.raise(["/keep"]); try await shield.raise(["/other"])
    #expect(text()?.hasSuffix("~/mine\n/other\n") == true)
    shield.lower(); shield.lower()
    #expect(text() == "~/mine" && (try? files.destinationOfSymbolicLink(atPath: file.path)) != nil)
    #expect(try files.contentsOfDirectory(atPath: folder.path).count == 2)
}

/// Mole's installer puts `mo` and `mole` side by side and writes the real folder in `mole`. Homebrew links both to that folder.
@Test(arguments: [true, false]) func defaultProtectionsAreFound(homebrew: Bool) async throws {
    let files = FileManager.default, root = files.temporaryDirectory.appending(path: "dustpaw-\(UUID())")
    let bin = root.appending(path: "bin"), mole = root.appending(path: "libexec")
    defer { try? files.removeItem(at: root) }
    for folder in [bin, mole.appending(path: "lib/core")] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
    try #"declare -a DEFAULT_WHITELIST_PATTERNS=("$HOME/keep" "DS_STORE")"#.write(to: mole.appending(path: "lib/core/base.sh"), atomically: true, encoding: .utf8)
    if homebrew {
        try "SCRIPT_DIR=\"$(dirname \"$SCRIPT_PATH\")\"\n".write(to: mole.appending(path: "mole"), atomically: true, encoding: .utf8)
        try files.createSymbolicLink(at: bin.appending(path: "mole"), withDestinationURL: mole.appending(path: "mole"))
        try files.createSymbolicLink(at: bin.appending(path: "mo"), withDestinationURL: bin.appending(path: "mole"))
    } else {
        try "SCRIPT_DIR=\(mole.path)\n".write(to: bin.appending(path: "mole"), atomically: true, encoding: .utf8)
        try "".write(to: bin.appending(path: "mo"), atomically: true, encoding: .utf8)
    }
    #expect(try await Mole.defaultProtections(bin.appending(path: "mo").path) == [NSHomeDirectory() + "/keep", "DS_STORE"])
}

@Test func withoutAListNothingIsCalledSafe() {
    let r = Report(run(.clean, "➤ Browsers\n  ○ Chrome cache · 3.56GB dry\n=====\nPotential space: 3.56GB\n====="))
    #expect(r.block(.safe) == nil && r.block(.notice)?.rows.map(\.name) == ["Browser caches"])
}

@Test func onlyThisRunsDeletionsCount() throws {
    let start = try #require(Mole.dates.date(from: "2026-12-22 18:00:00"))
    let items = Item.removed("""
    [2026-12-22 17:59:59] [clean run=a] REMOVED /Users/me/old (9GB)
    # ========== clean run=b session started at 2026-12-22 18:00:00 ==========
    [2026-12-22 18:00:01] [clean run=b] REMOVED /Users/me/Library/Caches/A (1) (15.2MB)
    [2026-12-22 18:00:02] [clean run=b] SKIPPED /Users/me/keep (whitelist)
    [2026-12-22 18:00:02] [clean-dry-run run=c] REMOVED /Users/me/never (1GB)
    [2026-12-22 18:00:03] [clean run=b] REMOVED /Users/me/.npm (owner command: npm cache)
    """, since: start)
    #expect(items.map(\.path) == ["/Users/me/Library/Caches/A (1)", "/Users/me/.npm"])
    #expect(items.map(\.bytes) == [15.2e6, 0])
}

/// Mole says "Cleanup complete" even when it gave up on a folder: only its log tells.
@Test func whatMoleDidNotFinishIsReported() throws {
    let start = try #require(Mole.dates.date(from: "2026-12-22 18:00:00"))
    let safe = Item.preview(list).filter { $0.kind == .safe }
    let log = """
    [2026-12-22 17:59:59] [clean run=a] FAILED /Users/me/Library/Caches/com.apple.helpd (removal timed out)
    [2026-12-22 18:00:01] [clean run=b] SKIPPED /Users/me/Library/Caches/Google (whitelist)
    [2026-12-22 18:00:01] [clean run=b] REMOVED /Users/me/Library/Caches/Google/Chrome/Default (1.42GB)
    [2026-12-22 18:00:02] [clean run=b] SKIPPED /Users/me/.npm/_cacache (whitelist)
    [2026-12-22 18:00:32] [clean run=b] FAILED /Users/me/Library/Caches/Arc (removal timed out)
    [2026-12-22 18:00:33] [clean run=b] SKIPPED /Users/me/Library/Logs/Claude (live user cache)
    [2026-12-22 18:00:34] [clean run=b] FAILED /Library/Caches/never-promised (auth required)
    """
    // What is deleted inside a promised folder counts for that folder, under the name the user ticked.
    let inside = "[2026-12-22 18:00:01] [clean run=b] REMOVED /Users/me/Library/Application Support/Arc/old/Crashpad (5MB)"
    #expect(Report(run(.clean, "", isPreview: false), items: Item.removed(inside, since: start, of: Item.preview(list))).block(.removed)?.rows.map(\.name) == ["Files of deleted apps"])
    let left = Item.left(log, since: start, of: safe)
    #expect(left.map(\.item.path) == ["/Users/me/Library/Caches/Arc", "/Users/me/Library/Logs/Claude"])
    let r = Report(run(.clean, "=====\nCleanup complete\nRemoved: 1.42GB · 1 item\n=====", isPreview: false), items: Item.removed(log, since: start), left: left)
    #expect(r.blocks.map(\.kind) == [.left, .removed])
    #expect(r.block(.left)?.rows.map(\.name) == ["Arc cache", "Claude logs"] && r.block(.left)?.rows.first?.contents == "up to 7.14\u{00A0}GB left")
    #expect(r.block(.left)?.rows.map(\.text) == ["Mole ran out of time. Scan again to finish.", "In use during the cleanup. Quit the app, then scan again."])
}

@Test func aRunCutShortSaysWhatIsStillThere() throws {
    let start = try #require(Mole.dates.date(from: "2026-12-22 18:00:00"))
    let log = """
    [2026-12-22 18:00:01] [clean run=b] REMOVED /Users/me/Library/Caches/Arc (7.14GB)
    [2026-12-22 18:00:02] [clean run=b] REMOVED /Users/me/Library/Caches/Google/Chrome/Default/Cache (420MB)
    [2026-12-22 18:00:02] [clean run=b] REMOVED /Users/me/Library/Caches/com.apple.helpd/a (47.2MB)
    """
    let promised = Item.preview(list).filter { $0.kind == .safe }, undone = Item.undone(log, since: start, of: promised)
    #expect(undone.map(\.path) == ["/Users/me/Library/Logs/Claude", "/Users/me/Library/Caches/Google/Chrome/Default"])
    let r = Report(run(.clean, "➤ Browsers\n  ✓ Arc cache · 7.14GB", isPreview: false), items: Item.removed(log, since: start, of: promised), undone: undone, stop: "")
    #expect(r.blocks.map(\.kind) == [.removed, .undone] && r.total == "7.61\u{00A0}GB")
    #expect(r.block(.undone)?.rows.map(\.name) == ["Browser caches", "Logs and crash reports"] && r.block(.undone)?.rows.first?.bytes == 1e9)
}

@Test func optimizeCutShort() {
    let text = "➤ Legacy Overrides\n  ○ Would remove override: App Nap\n➤ Prevent Finder .DS_Store\n  ○ .DS_Store prevention enabled\n"
    let planned = Report(run(.optimize, text + "=====\nWould apply 2 optimizations\n====="))
    // The second one has started, and says nothing yet.
    let r = Report(run(.optimize, "➤ Legacy Overrides\n  ✓ Removed override: App Nap\n➤ Prevent Finder .DS_Store", isPreview: false), planned: planned, stop: "")
    #expect(r.blocks.map(\.kind) == [.improved, .undone] && r.count == 1)
    #expect(r.block(.undone)?.rows.map(\.name) == ["USB and network drives"])
}

@Test func aStoppedRunFindsItsReport() throws {
    let json = #"{"sessions":[{"command":"clean","run_id":"20261222180000-411-7-9","ended_at":null,"items":1,"size":"1GB"}]}"#
    let session = try #require(History.decode(json).sessions.first)
    #expect(session.started == Mole.dates.date(from: "2026-12-22 18:00:00") && session.ended == nil)
}

/// The names must match between Swift and Avatar/cat.js, or the cat would silently stay as it was.
@Test func theCatKnowsEveryAct() {
    let page = String(decoding: PackageResources.cat_html, as: UTF8.self)
    for act in Mood.Act.allCases { #expect(page.contains("\(act.rawValue):{steps:"), "\(act)") }
}

@Test func realCleanAndPartialTotal() {
    #expect(run(.clean, "=====\nCleanup complete\n\u{1B}[0;32mRemoved: 19.2GB+ · 900 items\u{1B}[0m\n=====").total == "19.2\u{00A0}GB or more")
    #expect(run(.clean, "=====\nSystem was already clean; no additional space freed.\n=====").total == nil)
}

@Test func optimizeReport() {
    let text = """
    ➤ Finder Cache Refresh
      ○ QuickLook thumbnails refreshed
      ○ Icon services cache rebuilt
    ➤ App State Cleanup
      ○ App saved states optimized
    ➤ Database Optimization
      ◎ Close these apps before database optimization: Messages
    ➤ Prevent Finder .DS_Store
      ○ .DS_Store prevention enabled on network & USB volumes
    ➤ Network Stack Refresh
      ◎ Failed to inspect network health
    ➤ Periodic Maintenance
      ○ Periodic maintenance skipped (not available on this macOS version)
    ➤ Login Items
      ◎ Broken login item: Foo (app not found)
      ◎ 1 broken login item(s) · remove via System Settings
    ➤ Launch Agents Cleanup
      ○ Launch Agents all healthy
    =====
    Dry Run Complete, No Changes Made
    Would apply N optimizations
    =====
    """
    let r = Report(run(.optimize, text.replacing("N opt", with: "2 opt")))
    // Mole counts the file previews, and Dustpaw does not.
    #expect(r.count == 1 && r.canApply)
    #expect(r.block(.improvement)?.rows.map(\.name) == ["USB and network drives"])
    #expect(r.block(.onDemand)?.rows.map(\.name) == ["File previews"])
    #expect(r.block(.fine)?.rows.map(\.name) == ["Saved windows", "Background programs"])
    #expect(r.block(.aside)?.rows.map(\.text) == ["Quit Messages, then check again.", "No longer exists on your macOS."])
    #expect(r.block(.yours)?.rows.map(\.name) == ["Login items"])
    #expect(r.block(.failed)?.rows.map(\.name) == ["Network connection"])
    // Mole counts one more than its sentences show: the old windows are what it does not say.
    #expect(Report(run(.optimize, text.replacing("N opt", with: "3 opt"))).block(.improvement)?.rows.map(\.name) == ["Saved windows", "USB and network drives"])
}

/// Mole's preview announces what it then skips without a password, and the file previews without looking at them.
@Test func optimizeOffersOnlyWhatItCanDo() {
    let locked = """
    ➤ Finder Cache Refresh
      ○ QuickLook thumbnails refreshed
    ➤ Network Cache Refresh
      ○ DNS cache refreshed
    ➤ Network Stack Refresh
      ○ Network routing table refreshed
      ○ ARP cache cleared
    ➤ Permission Repair
      ○ User directory permissions repaired
    ➤ Spotlight Optimization
      ○ Spotlight index rebuild started
    ➤ Periodic Maintenance
      ○ Periodic maintenance triggered

    """
    let again = Report(run(.optimize, locked + "=====\nWould apply 6 optimizations\n====="))
    #expect(again.count == 0 && !again.canApply && again.blocks.map(\.kind) == [.onDemand, .aside])
    #expect(again.block(.aside)?.rows.map(\.name) == ["Website addresses", "Network connection", "Folder access", "Spotlight search", "macOS upkeep"])
    #expect(again.block(.aside)?.rows.allSatisfy { $0.text == "Needs an admin password." } == true)

    // A real run refreshes the previews every time: said, not counted.
    let done = Report(run(.optimize, """
    ➤ Finder Cache Refresh
      ✓ QuickLook thumbnails refreshed
    ➤ Network Cache Refresh
      ✓ Network cache refresh skipped (admin access required)
    ➤ Prevent Finder .DS_Store
      ✓ .DS_Store prevention enabled on network & USB volumes
    =====
    Applied 2 optimizations
    =====
    """, isPreview: false))
    #expect(done.count == 1 && done.blocks.map(\.kind) == [.improved, .onDemand, .aside])
    #expect(done.block(.onDemand)?.rows.map(\.text) == ["Refreshed with the rest."])
}

@Test func historyKeepsFinishedPreviewsToo() throws {
    let json = #"{"sessions":[{"command":"clean-dry-run","run_id":"a","ended_at":"2026-12-22 16:52:17","items":1,"size":"1GB"},{"command":"clean-dry-run","run_id":"x","ended_at":null,"items":0,"size":"0B"},{"command":"clean","run_id":"b","ended_at":null,"items":2,"size":"2GB"},{"command":"purge","run_id":"c","ended_at":"2026-12-22 16:52:17","items":2,"size":"2GB"}],"logs":{"operations":"/x"}}"#
    let h = try History.decode(json)
    #expect(h.sessions.map(\.runId) == ["a", "b"] && h.sessions[0].isPreview && h.logs?.operations == "/x")
}

@Test func snapshotWithoutBatteryOrLists() throws {
    let json = #"{"hardware":{"model":"Mac mini","cpu_model":"Apple M4"},"health_score":90,"cpu":{"usage":3.5,"load1":1.2,"logical_cpu":10},"memory":{"used":1,"total":2,"used_percent":50,"swap_used":0,"pressure":"normal"},"disks":null,"network":null,"batteries":null,"top_processes":null,"process_alerts":null}"#
    let s = try Snapshot.decode(json)
    #expect(s.disk == nil && s.cpu.logicalCpu == 10)
}

@Test func cancellingStopsTheWholeProcessGroup() async throws {
    let marker = "31\(Int.random(in: 1000...9999))"
    let script = FileManager.default.temporaryDirectory.appendingPathComponent("mo-\(marker)")
    try "#!/bin/bash\necho ready\nsleep \(marker)\n".write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    defer { try? FileManager.default.removeItem(at: script) }
    let task = Task { for try await line in Mole.lines([], executable: script.path) where line == "ready" { try await Task.sleep(for: .seconds(30)) } }
    // A busy machine takes its time.
    for _ in 0..<100 where !sleeping(marker) { try await Task.sleep(for: .milliseconds(100)) }
    #expect(sleeping(marker))
    task.cancel()
    for _ in 0..<100 where sleeping(marker) { try await Task.sleep(for: .milliseconds(100)) }
    #expect(!sleeping(marker))
}

private func sleeping(_ marker: String) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-f", "^sleep \(marker)"]
    p.standardOutput = FileHandle.nullDevice
    try? p.run(); p.waitUntilExit()
    return p.terminationStatus == 0
}

/// macOS reads the icons itself: one it cannot read, one cut at its edge, or a solid one with its detail filled in, would go unnoticed.
@MainActor @Test(arguments: Icon.allCases) func everyIconIsDrawn(icon: Icon) throws {
    let side = Int(icon.size) * 4
    let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    icon.image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
    NSGraphicsContext.restoreGraphicsState()
    func alpha(_ x: Int, _ y: Int) -> CGFloat { rep.colorAt(x: x, y: y)?.alphaComponent ?? 0 }
    let ink = (0..<side).flatMap { x in (0..<side).map { alpha(x, $0) } }.filter { $0 > 0.5 }.count
    #expect(Double(ink) / Double(side * side) > 0.03 && Double(ink) / Double(side * side) < 0.8)
    #expect(!(0..<side).contains { max(alpha($0, 0), alpha($0, side - 1), alpha(0, $0), alpha(side - 1, $0)) > 0.1 }, "it stays inside its box")
    if [.circleCheckSolid, .circleXSolid, .circleMinusSolid, .warningSolid].contains(icon) {
        let middle = side / 4..<side * 3 / 4
        #expect(middle.contains { x in middle.contains { alpha(x, $0) < 0.05 } }, "the detail is cut out")
    }
}

private func cleanScan(_ size: String) -> Report { Report(run(.clean, "➤ Browsers\n  ○ Chrome cache · \(size) dry\n=====\nPotential space: \(size)\n=====")) }
private func systemCheck(_ count: Int) -> Report { Report(run(.optimize, ["➤ Prevent Finder .DS_Store\n  ○ .DS_Store prevention enabled\n", "➤ Legacy Overrides\n  ○ Would remove override: App Nap\n"].prefix(count).joined() + "=====\nWould apply \(count) optimizations\n=====")) }
private func reportsFile() -> URL { FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json") }

@MainActor @Test func theMenuOpensTheLastReportAndHistoryAnOlderOne() throws {
    let file = reportsFile(), old = cleanScan("1.20GB"), last = cleanScan("3.56GB")
    defer { try? FileManager.default.removeItem(at: file) }
    try JSONEncoder().encode([old, last]).write(to: file)
    let model = Model(file: file)
    #expect(model.page == .overview && model.report == nil)
    model.go(.clean); #expect(model.report?.id == last.id)
    model.open(old); #expect(model.page == .clean && model.report?.id == old.id)
    model.go(.optimize); #expect(model.report == nil)
    model.go(.clean); #expect(model.report?.id == last.id)
}

@MainActor @Test func aResultIsAnnouncedUntilItIsRead() {
    let file = reportsFile(), model = Model(file: file), scan = cleanScan("3.56GB"), check = systemCheck(2)
    defer { try? FileManager.default.removeItem(at: file) }
    model.finish(scan); #expect(model.unread?.id == scan.id && model.mood.act == .asking)
    model.finish(check)
    #expect(model.mood.title.hasPrefix("3.56") && model.mood.detail == "Also 2 things to improve.")
    model.go(.clean); #expect(model.unread?.id == check.id)
    model.go(.overview); #expect(model.mood.title == "2 things to improve.")
    model.go(.optimize); #expect(model.unread == nil)
    // Its page is open: nothing to announce.
    model.finish(systemCheck(1)); #expect(model.unread == nil && model.report?.count == 1)
}

/// A fake Mole deletes one of the two files, then takes its time.
@MainActor @Test func stoppingACleanupTellsWhatIsGone() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let paths = "=== Browsers ===\n/Users/me/Library/Caches/Arc  # 7.14GB\n/Users/me/Library/Caches/Google/Chrome/Default  # 1.42GB\n"
    let list = folder.appending(path: "clean-list.txt"), log = folder.appending(path: "operations.log"), mo = folder.appending(path: "mo")
    try paths.write(to: list, atomically: true, encoding: .utf8)
    try """
    #!/bin/bash
    if [ "$1" = history ]; then echo '{"sessions":[],"logs":{"operations":"\(log.path)"}}'; exit; fi
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [clean run=t] REMOVED /Users/me/Library/Caches/Arc (7.14GB)" > "\(log.path)"
    echo "➤ Browsers"; echo "  ✓ Arc cache · 7.14GB"; sleep 300
    """.write(to: mo, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mo.path)

    let model = Model(file: folder.appending(path: "reports.json"), mole: mo.path)
    model.finish(Report(run(.clean, "=====\nPotential space: 8.56GB\nDetailed file list: \(list.path)\n====="), items: Item.preview(paths)))
    model.go(.clean)
    let ticked = model.selection
    // Nothing ticked: nothing starts.
    model.selection = []; model.apply(); #expect(!model.isRunning)
    model.selection = ticked; model.apply()
    while model.run?.steps.isEmpty == true { try await Task.sleep(for: .milliseconds(20)) }
    model.cancel(); #expect(model.isStopping && model.isRunning)
    while model.isRunning { try await Task.sleep(for: .milliseconds(20)) }
    let r = try #require(model.report)
    #expect(r.stop == "" && r.blocks.map(\.kind) == [.removed, .undone] && !model.isStopping && !model.isCelebrating)
    #expect(r.block(.removed)?.rows.first?.files?.map(\.name) == ["Arc cache"] && r.block(.undone)?.rows.first?.files?.map(\.name) == ["Chrome cache"])
    #expect(model.mood.title == "Stopped. 7.14\u{00A0}GB already freed." && model.mood.detail == "1.42\u{00A0}GB you chose is still there.")
    #expect(model.pending(.clean) == nil)
}

@MainActor @Test func aCheckupGoesOnWithTheSystem() {
    let file = reportsFile(), model = Model(file: file)
    defer { try? FileManager.default.removeItem(at: file) }
    model.next = .optimize
    #expect(model.finish(cleanScan("3.56GB")) == .optimize && model.next == nil && model.checked == [.clean])
    #expect(model.finish(systemCheck(2)) == nil && model.checked == [.clean, .optimize])
    model.cancel()
    #expect(model.checked.isEmpty)
}

@Test func theRingFillsWithTheSections() {
    var run = Run(action: .optimize, isPreview: true, expectedSections: 4)
    #expect(run.part == 0)
    run.ingest("➤ One"); #expect(run.part == 0.125)
    // More sections than last time: full, never over.
    for title in ["Two", "Three", "Four", "Five", "Six"] { run.ingest("➤ \(title)") }
    #expect(run.part < 1 && run.part > 0.9)
}
