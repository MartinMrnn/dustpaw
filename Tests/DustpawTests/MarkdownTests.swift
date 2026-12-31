import SwiftUI
import Testing
@testable import Dustpaw

private func words(_ part: Markdown.Part) -> String { String(part.text.characters) }

@Test func aSkillIsLaidOut() throws {
    let page = Markdown("""
    ---
    name: voice
    description: How we write
    allowed-tools: Read, Grep
    ---
    # Voice

    Say **what** it does, in
    one line. See [the guide](https://example.com) and [the notes](notes/a.md) for <project>.

    - Short
      1. Shorter
    - [x] Read aloud

      Twice.

    <IMPORTANT>
    Never *shout*.
    </IMPORTANT>

    <!-- not for people -->

    ```sh
    <b>
    say hello
    ```

    | Say | Not |
    |---|---|
    | use | utilize |
    | now |  |

    ---
    > Done.
    """)
    #expect(page.settings.map(\.name) == ["allowed-tools"] && page.settings.map(\.value) == ["Read, Grep"], "its name and what it does are already next to it")
    #expect(page.parts.map(\.kind) == [.title(1), .text, .text, .text, .text, .text, .tag, .text, .tag, .code, .table, .line, .text], "\(page.parts.map(\.kind))")
    #expect(words(page.parts[1]) == "Say what it does, in one line. See the guide and the notes for <project>.")
    #expect(page.parts[1].text.runs.compactMap { $0.link?.absoluteString } == ["https://example.com"], "a link to a file next to it leads nowhere from here")
    #expect(page.parts[2...5].map { $0.mark ?? "" } == ["•", "1.", "☑", ""] && page.parts[2...5].map(\.depth) == [1, 2, 1, 1] && words(page.parts[4]) == "Read aloud")
    #expect(words(page.parts[6]) == "<IMPORTANT>" && words(page.parts[7]) == "Never shout." && words(page.parts[9]) == "<b>\nsay hello")
    #expect(page.parts[10].rows.map { $0.map { String($0.characters) } } == [["Say", "Not"], ["use", "utilize"], ["now", ""]])
    #expect(page.parts[12].isQuote && !page.parts[1].isQuote && Set(page.parts.map(\.id)).count == page.parts.count)
}

/// With a long cell, the grid of macOS was drawn over what follows it: here a blue link, with nothing dark allowed under it.
@MainActor @Test(arguments: [320.0, 600.0]) func nothingIsDrawnOverWhatFollowsATable(width: Double) async throws {
    let long = String(repeating: "a long command, then its answer ", count: 20)
    let page = Markdown("| Need | Command |\n|---|---|\n| Look for a page by its title | short |\n| Send a picture | \(long) |\n\n[████](https://example.com)")
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: 1400), styleMask: .borderless, backing: .buffered, defer: false)
    // The dark pixels are the words: not on a dark Mac.
    window.appearance = NSAppearance(named: .aqua)
    window.isReleasedWhenClosed = false
    let view = NSHostingView(rootView: ScrollView { PageText(page: page) }.frame(width: width, height: 1400).background(.white))
    window.contentView = view
    try await Task.sleep(for: .milliseconds(50))
    view.layoutSubtreeIfNeeded()
    let map = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: map)
    let data = try #require(map.bitmapData), step = map.bitsPerPixel / 8
    var blue = 0, dark = 0
    for y in 0..<map.pixelsHigh {
        for x in 0..<map.pixelsWide {
            let dot = data + y * map.bytesPerRow + x * step
            if dot[0] < 70, dot[2] > 180 { blue = y } else if dot[0] < 120, dot[2] < 120 { dark = y }
        }
    }
    #expect(dark > 0 && blue > dark, "blue \(blue), dark \(dark)")
}

@Test func aNarrowColumnTakesWhatItNeeds() {
    #expect(TableLayout.widths([120.0, 4000.0], in: 600) == [120.0, 462.0])
    #expect(TableLayout.widths([100.0, 80.0], in: 600) == [100.0, 80.0])
    #expect(TableLayout.widths([4000.0, 4000.0], in: 600) == [291.0, 291.0])
}

@Test func aLongTextIsCutAndNothingElseIsRead() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "md-\(UUID())")
    try FileManager.default.createDirectory(at: folder.appending(path: "voice"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let skill = folder.appending(path: "voice/SKILL.md"), agent = folder.appending(path: "tester.toml")
    try Data(("# Voice\n\n" + String(repeating: "word ", count: 60_000)).utf8).write(to: skill); try Data("x".utf8).write(to: agent)
    let page = try #require(Markdown(file: skill))
    #expect(page.isCut && page.parts.count == 2 && Markdown(file: folder.appending(path: "gone.md")) == nil)
    func gear(_ kind: Gear.Kind, _ file: URL) -> Gear { Gear(kind: kind, name: "x", file: file, readers: []) }
    #expect(gear(.skill, folder.appending(path: "voice")).page == skill && gear(.instructions, skill).page == skill)
    #expect(gear(.agent, agent).page == nil && gear(.skill, folder).page == nil && gear(.connector, skill).page == nil, "settings may hold keys")
}
