import Foundation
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
