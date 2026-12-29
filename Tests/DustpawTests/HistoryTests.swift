import Foundation
import Testing
@testable import Dustpaw

/// A made-up Mac whose caches change from one day to the next, and a fake Mole that keeps its history.
private final class Mac {
    let folder = FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID())")
    var file: URL { folder.appending(path: "reports.json") }
    private var mo: String { folder.appending(path: "mo").path }

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try """
        #!/bin/bash
        cd "\(folder.path)"
        if [ "$1" = history ]; then echo "{\\"sessions\\":[$(cat sessions 2>/dev/null)],\\"logs\\":{\\"operations\\":\\"$PWD/operations.log\\"}}"; exit; fi
        [ "$1" = clean ] || exit 0
        sleep 1; while [ -e slow ]; do sleep 0.05; done
        total=$(cat total); kind=clean; [ "$2" = --dry-run ] && kind=clean-dry-run
        echo "➤ Browsers"; echo "  ✓ Browser cache · $total"
        if [ "$2" = --dry-run ]; then cp today clean-list.txt; else
            grep '^/' clean-list.txt | while read -r path _ size; do echo "[$(date '+%Y-%m-%d %H:%M:%S')] [clean run=t] REMOVED $path ($size)" >> operations.log; done; fi
        line="{\\"command\\":\\"$kind\\",\\"run_id\\":\\"$(date +%Y%m%d%H%M%S)-$$\\",\\"ended_at\\":\\"$(date '+%Y-%m-%d %H:%M:%S')\\",\\"items\\":1,\\"size\\":\\"$total\\"}"
        [ -s sessions ] && line="$line,$(cat sessions)"; echo "$line" > sessions
        echo =====; [ "$2" = --dry-run ] && echo "Potential space: $total" || echo "Removed: $total"
        [ "$2" = --dry-run ] && echo "Detailed file list: $PWD/clean-list.txt"; echo =====
        """.write(toFile: mo, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mo)
    }
    deinit { try? FileManager.default.removeItem(at: folder) }

    func holds(_ paths: String, total: String) throws {
        try "=== Browsers ===\n\(paths)\n".write(to: folder.appending(path: "today"), atomically: true, encoding: .utf8)
        try total.write(to: folder.appending(path: "total"), atomically: true, encoding: .utf8)
    }
    var isSlow = false { didSet { let path = folder.appending(path: "slow").path; if isSlow { FileManager.default.createFile(atPath: path, contents: nil) } else { try? FileManager.default.removeItem(atPath: path) } } }
    @MainActor func model() -> Model { Model(file: file, mole: mo) }
}
@MainActor private func wait(_ isDone: () -> Bool) async throws { for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }; try #require(isDone()) }
@MainActor private func files(_ model: Model) -> [String] { model.report?.blocks.flatMap(\.rows).flatMap { $0.files ?? [] }.map { "\($0.name) \(bytes($0.bytes))" } ?? [] }

@MainActor @Test func anOldReportStaysAsItWas() async throws {
    let mac = try Mac(), model = mac.model()
    try mac.holds("/Users/me/Library/Caches/Arc  # 7.14GB", total: "7.14GB")
    model.preview(.clean); try await wait { !model.isRunning }
    mac.isSlow = true; model.apply()
    model.go(.overview); model.go(.clean); #expect(model.cast.things.map(\.name) == ["Arc cache"], "left and back during the cleanup")
    mac.isSlow = false; try await wait { !model.isRunning }
    // The next day, other files.
    try mac.holds("/Users/me/Library/Caches/Google/Chrome/Default  # 1.42GB", total: "1.42GB")
    model.preview(.clean); try await wait { !model.isRunning }
    model.apply(); try await wait { !model.isRunning }

    let again = mac.model()
    // Reads the history, without the live metrics.
    again.cancel(); try await wait { again.sessions.count == 4 }
    for (session, file) in zip(again.sessions, ["Chrome cache 1.42\u{00A0}GB", "Chrome cache 1.42\u{00A0}GB", "Arc cache 7.14\u{00A0}GB", "Arc cache 7.14\u{00A0}GB"]) {
        again.go(.history); again.open(try #require(again.report(for: session)))
        #expect(files(again) == [file], "\(session.command) of \(session.size ?? "")")
        #expect(session.size.flatMap(Run.size) == again.report?.total)
    }

    // The same while Mole looks at the Mac of today.
    let old = try #require(again.reports.first { !$0.isPreview })
    mac.isSlow = true; again.preview(.clean); again.go(.history); again.open(old)
    #expect(again.mood.title == "7.14\u{00A0}GB freed." && !again.isOnStage, "\(again.mood.title)")
    mac.isSlow = false; try await wait { !again.isRunning }
    #expect(files(again) == ["Arc cache 7.14\u{00A0}GB"], "the new scan does not take its place")
}

private func done(_ text: String, _ action: Dustpaw.Action = .clean, isPreview: Bool = false) -> Report {
    var run = Run(action: action, isPreview: isPreview)
    text.split(separator: "\n").forEach { run.ingest(String($0)) }
    return Report(run)
}
private let cleaned = "➤ Browsers\n  ✓ Chrome cache · 9.06GB\n=====\nRemoved: 9.06GB\n=====", found = "➤ Browsers\n  ○ Chrome cache · 9.06GB dry\n=====\nPotential space: 9.06GB\n====="

/// The report stays as long as its page is open, then the page is ready for the next scan.
@MainActor @Test(arguments: [true, false]) func aReadReportLeavesThePage(withDone: Bool) throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), model = Model(file: file, mole: nil)
    defer { try? FileManager.default.removeItem(at: file) }
    var hidden = 0; model.turn = { hidden += 1; $0() }
    // It ended while another page was open: it waits there.
    model.go(.files); model.finish(done(cleaned)); hidden = 0
    model.go(.clean); #expect(model.report?.total == "9.06\u{00A0}GB" && !model.isOnStage && hidden == 1)
    model.go(.clean); #expect(model.report != nil && hidden == 1, "a click on the open page changes nothing")
    if withDone { model.close() } else { model.go(.overview); model.go(.clean) }
    #expect(model.report == nil && model.isOnStage && model.mood.title == "Free up some space." && hidden == (withDone ? 2 : 3), "the cat never moves in sight")

    let last = try #require(model.last), n = hidden
    #expect(last.gain == "9.06\u{00A0}GB" && dayName(last.date) == "today" && dayName(last.date - 86400) == "yesterday")
    model.open(last); #expect(model.isOld && model.heading == .history && !model.isOnStage && hidden == n + 1 && model.mood.detail.hasPrefix("Report from"))
    #expect(model.behind(nil)?.page == .clean, "where the click was"); model.goBack(nil); #expect(model.isOnStage && !model.isOld && model.heading == .clean && model.behind(nil) == nil)
    model.go(.history); model.open(last); #expect(model.isOld && model.behind(nil)?.page == .history); hidden = n + 1
    model.go(.clean); #expect(model.report == nil && !model.isOld && hidden == n + 2)

    // After a restart too, and in Optimize.
    let again = Model(file: file, mole: nil)
    again.go(.clean); #expect(again.report == nil && again.last?.id == last.id)
    again.go(.optimize); again.finish(done("➤ Prevent Finder .DS_Store\n  ✓ .DS_Store prevention enabled\n=====\nApplied 1 optimizations\n=====", .optimize))
    #expect(again.report != nil); again.close(); #expect(again.report == nil && again.last?.gain == "1 fix")
}

@MainActor @Test func aScanToDecideOnStays() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), scan = done(found, isPreview: true)
    defer { try? FileManager.default.removeItem(at: file) }
    var old = done(found, isPreview: true); old.date = .now - 3700
    for (report, stays) in [(scan, true), (old, false)] {
        try JSONEncoder().encode([report]).write(to: file)
        let model = Model(file: file, mole: nil)
        for page in [Page.clean, .history, .clean] { model.go(page) }
        #expect((model.report != nil) == stays && model.isOnStage != stays)
        // From the history, the same scan is ready to go on.
        model.go(.history); model.open(report); #expect(model.isOld != stays && model.heading == (stays ? .clean : .history))
        model.goBack(nil); #expect(model.page == .history, "either way, back in the list")
    }
}

/// One for all the tests: a slow machine may use it minutes later, so what is still young enough is so by an hour.
private let monthAgo = Calendar.current.date(byAdding: .month, value: -1, to: .now)!
private func dated(_ report: Report, _ date: Date) -> Report { var report = report; report.date = date; return report }

/// Older reports leave the file too, whichever page would have shown them.
@MainActor @Test func reportsAreKeptOneMonth() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: file) }
    func saved() throws -> [Report.ID] { try JSONDecoder().decode([Report].self, from: Data(contentsOf: file)).map(\.id) }
    let over = dated(done(cleaned), monthAgo - 60), under = dated(done(cleaned), monthAgo + 3600)
    try JSONEncoder().encode([over, under]).write(to: file)
    let model = Model(file: file, mole: nil)
    model.go(.clean)
    var left = try saved()
    #expect(model.last?.id == under.id && left == [under.id])

    // The only one is too old: the page is as on the first day, and a scan still ends well.
    try JSONEncoder().encode([over]).write(to: file)
    let alone = Model(file: file, mole: nil)
    alone.go(.clean)
    #expect(alone.last == nil && alone.report == nil && alone.isOnStage)
    #expect(alone.pending(.clean) == nil && alone.lastTime(.clean) == nil && alone.sessions.isEmpty)
    left = try saved()
    #expect(left.isEmpty)
    alone.finish(done(found, isPreview: true))
    #expect(alone.report?.canApply == true)

    // Dustpaw stays open for weeks: the next page forgets what got too old since.
    alone.finish(over); alone.go(.optimize)
    left = try saved()
    #expect(alone.reports.count == 1 && left.count == 1)
}

@MainActor @Test func aBusyMonthKeepsEveryReport() {
    let file = FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), model = Model(file: file, mole: nil)
    defer { try? FileManager.default.removeItem(at: file) }
    for _ in 0..<30 { model.finish(done(found, isPreview: true)) }
    #expect(model.reports.count == 30 && Model(file: file, mole: nil).reports.count == 30)
}

/// Mole's log is Mole's: its older lines are only left out.
@MainActor @Test func molesOlderLinesAreNotShown() async throws {
    let mac = try Mac(), log = mac.folder.appending(path: "sessions")
    func line(_ id: String, _ end: Date?) -> String { #"{"command":"clean","run_id":"\#(id)","ended_at":\#(end.map { "\"\(Mole.dates.string(from: $0))\"" } ?? "null"),"items":1,"size":"1GB"}"# }
    func start(_ date: Date) -> String { Mole.dates.string(from: date).filter(\.isNumber) + "-1" }
    let lines = [line("under", monthAgo + 3600), line(start(monthAgo + 3600), nil), line("over", monthAgo - 60), line(start(monthAgo - 60), nil)].joined(separator: ",")
    try lines.write(to: log, atomically: true, encoding: .utf8)
    let model = mac.model()
    #expect(model.sessions.isEmpty)
    model.cancel(); try await wait { !model.history.isEmpty }
    #expect(model.sessions.map(\.runId) == ["under", start(monthAgo + 3600)])
    #expect(model.history.count == 4, "the board still knows the last cleanup")
    let after = try String(contentsOf: log, encoding: .utf8)
    #expect(after == lines)
}
