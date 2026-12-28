import AppKit
import SwiftUI
import Testing
@testable import Dustpaw

/// A report as rich as they come: `cards` in each block, and a long word of advice.
private func made(_ blocks: [(kind: Report.Kind, cards: Int)], files: Int = 3, apps: String? = "Google Chrome, Visual Studio Code, Slack, Notion, Figma and Spotify", action: Action = .clean) -> Report {
    let rows = { (block: (kind: Report.Kind, cards: Int)) in (0..<block.cards).map { n in
        Report.Row(name: "\(block.kind.rawValue) \(n)", text: "Temporary files. The apps recreate them when needed.", bytes: 3e6, files: (0..<files).map { .init(name: "File \($0)", bytes: 1e6, parts: []) })
    } }
    let json: [String: Any] = ["id": UUID().uuidString, "action": action.rawValue, "isPreview": true, "date": Date.now.timeIntervalSinceReferenceDate, "bytes": 3e9, "count": 4, "sections": 14, "listPath": "/list.txt", "total": "3 GB", "skippedApps": apps as Any? ?? NSNull(),
        "blocks": blocks.map { ["kind": $0.kind.rawValue, "rows": try! JSONSerialization.jsonObject(with: JSONEncoder().encode(rows($0)))] }]
    return try! JSONDecoder().decode(Report.self, from: JSONSerialization.data(withJSONObject: json))
}
@MainActor private func model() throws -> Model { try Model(file: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json"), defaults: #require(UserDefaults(suiteName: "test-\(UUID())")), mole: nil, sensors: { _ in .init() }) }

/// That nobody has read.
@MainActor private func unread() -> FilesModel { FilesModel(home: URL(fileURLWithPath: "/nowhere"), defaults: UserDefaults(suiteName: "test-\(UUID())")!) }

/// `ReportView` counts the height of its cards instead of building every size: the count has to be what is drawn.
@MainActor @Test(arguments: [138, 126, 112, 98, 78] as [CGFloat]) func theReportKnowsItsHeight(_ height: CGFloat) throws {
    let model = try model(), files = unread(), doors = files.doors
    for report in [made([(.safe, 4), (.notice, 3), (.yours, 5)]), made([(.improvement, 4), (.yours, 1), (.fine, 9), (.onDemand, 3), (.aside, 5)], apps: nil, action: .optimize), made([(.removed, 1), (.left, 2), (.undone, 6)])] {
        for width in [724, 850, 1200] as [CGFloat] { for isPending in [true, false] {
            let alone = ReportCards(report: report, isPending: isPending, isOld: false, height: height)
            let cards = ReportCards(report: report, isPending: isPending, isOld: false, height: height, doors: doors)
            for cards in [alone, cards] {
                let drawn = NSHostingView(rootView: cards.environment(model).environment(files).frame(width: width)).fittingSize.height
                #expect(abs(cards.tall(in: width) - drawn) < 1.5, "\(report.blocks.map(\.kind)) \(width) \(isPending)")
            }
            // Only a scan of Clean that can still be used leads to Files.
            let more = cards.tall(in: width) - alone.tall(in: width), leads = isPending && report.action == .clean
            #expect(leads ? more > 84 : more == 0)
        } }
    }
}

private func reading(_ usage: Double) throws -> Snapshot {
    try Snapshot.decode(#"{"hardware":{"model":"Mac mini","cpu_model":"Apple M4"},"health_score":90,"cpu":{"usage":\#(usage),"load1":1.2,"logical_cpu":10},"memory":{"used":1,"total":2,"used_percent":50,"swap_used":0,"pressure":"normal"},"disks":[{"used":1,"total":2,"used_percent":50,"external":false}]}"#)
}

/// New figures come every 2 seconds: they change the cards, not the whole page and the place of every card.
@MainActor @Test func aReadingLeavesTheBoardAlone() async throws {
    let model = try model()
    await model.take(try reading(3))
    nonisolated(unsafe) var isLaidOutAgain = false
    withObservationTracking { _ = (model.board, model.isStandard, model.library, model.hasFigures) } onChange: { isLaidOutAgain = true }
    await model.take(try reading(4))
    #expect(model.board.places[.disk] != nil && !isLaidOutAgain)
}

/// Nothing is drawn for nobody, and the graphs miss nothing.
@MainActor @Test func outOfSightTheFiguresWait() async throws {
    let model = try model(), line = try reading(3.5)
    await model.take(line)
    model.isOutOfSight = true
    for _ in 0..<70 { await model.take(line) }
    #expect(model.cpu.count == 1)
    model.isOutOfSight = false
    #expect(model.cpu.count == 60)
    await model.take(line); #expect(model.cpu.count == 60)
}

/// Lays the view out, then says how many sizes it had to write.
@MainActor private func sizes(_ host: NSHostingView<some View>, _ size: CGSize) -> Int {
    let before = sizesWritten
    host.setFrameSize(size); host.layoutSubtreeIfNeeded()
    return sizesWritten - before
}

/// Up to 1.7.1, a small window built the report in every size to find the one that fits: four times the work here.
@MainActor @Test func aSmallWindowDrawsTheReportOnce() throws {
    let report = made([(.safe, 4), (.notice, 4), (.yours, 4)]), model = try model()
    let alone = sizes(NSHostingView(rootView: ReportCards(report: report, isPending: true, isOld: false, height: 98).environment(model)), CGSize(width: 800, height: 480))
    let host = NSHostingView(rootView: ReportView(report: report, isPending: true).environment(model).environment(unread()))
    let count = sizes(host, CGSize(width: 800, height: 480))
    #expect(alone > 12 && count < alone * 2, "\(count) against \(alone)")
}

/// Up to 1.7.1, a card of 400 files built its 400 lines at once: 0.7 s without an answer on an M4.
@MainActor @Test func anOpenCardBuildsTheLinesInSight() throws {
    let row = made([(.safe, 1)], files: 400).blocks[0].rows[0], model = try model()
    let host = NSHostingView(rootView: OpenCard(row: row, kind: .safe, canPick: true, scale: row.bytes, origin: CGRect(x: 0, y: 0, width: 180, height: 126), room: CGSize(width: 850, height: 600)).environment(model))
    let count = sizes(host, CGSize(width: 850, height: 600))
    #expect(count > 8 && count < 80, "\(count)")
}
