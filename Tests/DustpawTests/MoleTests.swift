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
    #expect(r.block(.safe)?.rows.map(\.name) == ["Browsers", "Logs and crash reports", "macOS"])
    #expect(r.block(.safe)?.rows.first?.contents == "Arc 7.14\u{00A0}GB, Chrome 1.42\u{00A0}GB")
    // Anything lost for good, or in a place we do not know, is never called safe. A deleted app's settings neither, whatever the path.
    #expect(r.block(.notice)?.rows.map(\.name) == ["Developer tools", "Deleted app leftovers", "Trash"])
    #expect(r.block(.notice)?.rows.last?.contents == "photo (1).jpg 2\u{00A0}MB")
    #expect(r.block(.yours)?.rows.map(\.name) == ["AI agent worktrees"])
    // Paths counted twice by Mole are counted once.
    #expect(abs((r.block(.notice)?.rows.first?.bytes ?? 0) - 2147.8e6) < 1)
    #expect(try JSONDecoder().decode(Report.self, from: JSONEncoder().encode(r)).blocks.count == 3)
    #expect(Report(run(.clean, "=====\nPotential space: 1GB\n====="), items: Item.preview("=== X ===\n/opt/strange  # 1GB")).block(.notice)?.rows.map(\.name) == ["Other places"])
}

@Test func cleaningOneVerdictProtectsTheOther() throws {
    let r = Report(run(.clean, "=====\nPotential space: 10.82GB\n====="), items: Item.preview(list))
    func covers(_ rules: [String], _ path: String) -> Bool { rules.contains { path == $0 || path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/") } }
    let safe = ["Library/Caches/Arc", "Library/Caches/com.apple.helpd", "Library/Logs/Claude", "Library/Caches/Google/Chrome/Default"].map { "/Users/me/" + $0 }
    let notice = ["Library/Caches/org.swift.swiftpm", ".Trash/photo (1).jpg", ".npm/_cacache", "Library/Application Support/Arc/old"].map { "/Users/me/" + $0 } + ["/opt/strange"]

    let rules = try #require(r.protections(keepingAllBut: [.safe], list: list, home: "/Users/me"))
    #expect(notice.allSatisfy { covers(rules, $0) } && !safe.contains { covers(rules, $0) })
    // The whole folder, so that what npm adds in the meantime is kept too. Homebrew cleans without giving a path.
    #expect(rules.contains("/Users/me/.npm") && rules.contains("/Users/me/Library/Caches/Homebrew"))
    let others = try #require(r.protections(keepingAllBut: [.notice], list: list, home: "/Users/me"))
    #expect(safe.allSatisfy { covers(others, $0) } && !notice.contains { covers(others, $0) })

    // Mole skips a line with "..", and reads * as a wildcard: the folder above is protected instead.
    let odd = "=== X ===\n/Users/me/Library/Caches/Arc  # 1MB\n/Users/me/.npm/a..b/c  # 1MB\n/Users/me/dev/*x/y  # 1MB"
    #expect(try #require(Report(run(.clean, "=====\nPotential space: 3MB\n====="), items: Item.preview(odd)).protections(keepingAllBut: [.safe], list: odd, home: "/nowhere")).filter { $0.hasPrefix("/Users") } == ["/Users/me/.npm", "/Users/me/dev"])
    // Another list than the report's: refuse.
    #expect(r.protections(keepingAllBut: [.safe], list: list.replacing("2.00GB", with: "1.00GB"), home: "/Users/me") == nil)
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
    #expect(r.block(.safe) == nil && r.block(.notice)?.rows.map(\.name) == ["Browsers"])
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
    let left = Item.left(log, since: start, of: safe)
    #expect(left.map(\.item.path) == ["/Users/me/Library/Caches/Arc", "/Users/me/Library/Logs/Claude"])
    let r = Report(run(.clean, "=====\nCleanup complete\nRemoved: 1.42GB · 1 item\n=====", isPreview: false), items: Item.removed(log, since: start), left: left)
    #expect(r.blocks.map(\.kind) == [.left, .removed])
    #expect(r.block(.left)?.rows.map(\.name) == ["Arc", "Claude"] && r.block(.left)?.rows.first?.contents == "up to 7.14\u{00A0}GB left")
    #expect(r.block(.left)?.rows.map(\.text) == ["Mole ran out of time. Scan again to finish.", "In use during the cleanup. Quit the app, then scan again."])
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
    #expect(r.count == 2 && r.canApply)
    #expect(r.block(.improvement)?.rows.map(\.name) == ["File previews", "USB and network drives"])
    #expect(r.block(.fine)?.rows.map(\.name) == ["Saved windows", "Background programs"])
    #expect(r.block(.aside)?.rows.map(\.text) == ["Quit Messages, then check again.", "No longer exists on your macOS."])
    #expect(r.block(.yours)?.rows.map(\.name) == ["Login items"])
    #expect(r.block(.failed)?.rows.map(\.name) == ["Network connection"])
    // Mole counts one more than its sentences show: the old windows are what it does not say.
    #expect(Report(run(.optimize, text.replacing("N opt", with: "3 opt"))).block(.improvement)?.rows.count == 3)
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
    try await Task.sleep(for: .seconds(1))
    #expect(sleeping(marker))
    task.cancel()
    try await Task.sleep(for: .seconds(1))
    #expect(!sleeping(marker))
}

private func sleeping(_ marker: String) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-f", "^sleep \(marker)"]
    p.standardOutput = FileHandle.nullDevice
    try? p.run(); p.waitUntilExit()
    return p.terminationStatus == 0
}

/// macOS reads the icons itself: one it cannot read, or a solid one with its detail filled in, would go unnoticed.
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
    if [.circleCheckSolid, .circleXSolid, .circleMinusSolid, .warningSolid].contains(icon) {
        let middle = side / 4..<side * 3 / 4
        #expect(middle.contains { x in middle.contains { alpha(x, $0) < 0.05 } }, "the detail is cut out")
    }
}

private func cleanScan(_ size: String) -> Report { Report(run(.clean, "➤ Browsers\n  ○ Chrome cache · \(size) dry\n=====\nPotential space: \(size)\n=====")) }
private func systemCheck(_ count: Int) -> Report { Report(run(.optimize, "➤ Finder Cache Refresh\n  ○ QuickLook thumbnails refreshed\n=====\nWould apply \(count) optimizations\n=====")) }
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
    #expect(model.mood.title.hasPrefix("3.56") && model.mood.detail == "Also 2 things to improve.\nNothing has changed yet.")
    model.go(.clean); #expect(model.unread?.id == check.id)
    model.go(.overview); #expect(model.mood.title == "2 things to improve.")
    model.go(.optimize); #expect(model.unread == nil)
    // Its page is open: nothing to announce.
    model.finish(systemCheck(1)); #expect(model.unread == nil && model.report?.count == 1)
}

@MainActor @Test func aCheckupGoesOnWithTheSystem() {
    let file = reportsFile(), model = Model(file: file)
    defer { try? FileManager.default.removeItem(at: file) }
    model.next = .optimize
    #expect(model.finish(cleanScan("3.56GB")) == .optimize && model.next == nil)
    #expect(model.finish(systemCheck(2)) == nil)
}
