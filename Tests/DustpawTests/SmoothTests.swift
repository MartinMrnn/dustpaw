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
@MainActor private func model() throws -> Model { try Model(file: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json"), defaults: #require(UserDefaults(suiteName: "test-\(UUID())")), mole: nil) }

/// `ReportView` counts the height of its cards instead of building every size: the count has to be what is drawn.
@MainActor @Test(arguments: [138, 126, 112, 98, 78] as [CGFloat]) func theReportKnowsItsHeight(_ height: CGFloat) throws {
    let model = try model()
    for report in [made([(.safe, 4), (.notice, 3), (.yours, 5)]), made([(.improvement, 4), (.yours, 1), (.fine, 9), (.onDemand, 3), (.aside, 5)], apps: nil, action: .optimize), made([(.removed, 1), (.left, 2), (.undone, 6)])] {
        for width in [724, 850, 1200] as [CGFloat] { for isPending in [true, false] {
            let cards = ReportCards(report: report, isPending: isPending, isOld: false, height: height)
            let drawn = NSHostingView(rootView: cards.environment(model).frame(width: width)).fittingSize.height
            #expect(abs(cards.tall(in: width) - drawn) < 1.5, "\(report.blocks.map(\.kind)) \(width) \(isPending)")
        } }
    }
}
