import Foundation
import Testing
@testable import Dustpaw

/// A made-up home folder with its own Trash: the real one is never touched.
@MainActor private final class Home {
    let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "dustpaw-\(UUID())")
    let files: FilesModel, ai: AIModel, trash: Trash, apps = MadeUpApps()
    init() throws {
        let bin = url.appending(path: ".Trash")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        files = FilesModel(home: url)
        ai = AIModel(home: url, root: url)
        trash = Trash(files: files, ai: ai, apps: apps.seen()) { item in
            // Like a folder macOS keeps to itself.
            if item.lastPathComponent.contains("locked") { throw CocoaError(.fileWriteNoPermission) }
            let there = bin.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: item, to: there)
            return there
        }
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult func add(_ path: String, _ text: String = String(repeating: "x", count: 1_100_000)) throws -> URL {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        return file
    }
    func read() { files.scan = HomeScan.read(url); files.copies = HomeScan.copies(in: files.scan!.items) }
    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: url.appending(path: path).path) }
    var there: [String] { files.scan!.items.map { String($0.path.dropFirst(url.path.count + 1)) }.sorted() }
}

@MainActor @Test func aFileGoesToTheTrashAndComesBack() throws {
    let home = try Home(), film = try home.add("Movies/film.mov")
    try home.add("Desktop/film copy.mov")
    home.read()
    home.trash.move("film.mov", [film])
    #expect(!home.exists("Movies/film.mov") && home.there == ["Desktop/film copy.mov"])
    #expect(home.files.copies!.isEmpty, "the other pages follow")
    #expect(home.trash.note?.text == "“film.mov” is in the Trash.")
    let undo = try #require(home.trash.note?.undo)
    undo()
    #expect(home.exists("Movies/film.mov") && home.there.count == 2 && home.files.copies!.count == 1)
    #expect(home.trash.note == nil)
}

@MainActor @Test func itAsksFirstWhenSomethingCanBeLost() throws {
    let home = try Home(), model = try home.add(".tool/model.bin")
    home.trash.move("model.bin", [model], risks: ["It is in use."])
    #expect(home.exists(".tool/model.bin") && home.trash.question?.risks == ["It is in use."])
    let question = try #require(home.trash.question)
    question.go()
    #expect(!home.exists(".tool/model.bin") && home.trash.note?.undo != nil)
}

@MainActor @Test func anOpenAppLeavesOnceItIsClosed() async throws {
    let home = try Home(), app = try home.add("Applications/Notes.app/Contents/Info.plist", "x").deletingLastPathComponent().deletingLastPathComponent()
    func wait(_ isDone: () -> Bool) async throws { for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }; try #require(isDone()) }
    func isAsked() -> Bool { home.trash.question != nil }
    home.apps.open(app.path)
    home.trash.move(app: "Notes", app)
    let closing = try #require(home.trash.closing)
    #expect(closing.title == "Notes is open" && home.trash.note == nil)
    closing.quit(); #expect(home.apps.asked == [app.path])
    home.apps.close(app.path)
    try await wait(isAsked)
    #expect(home.trash.closing == nil && home.trash.question?.name == "Notes" && app.isThere, "nothing moves without a last word")
    // Open again before the answer.
    let first = try #require(home.trash.question); home.apps.open(app.path); first.go()
    #expect(home.trash.closing != nil && home.trash.question == nil && app.isThere)
    home.trash.callOff()
    #expect(home.trash.closing == nil)
    try await wait { home.apps.watchers == 0 }
    home.apps.close(app.path)
    #expect(home.trash.question == nil && app.isThere, "called off")
    home.trash.move(app: "Notes", app)
    #expect(!app.isThere && home.trash.note?.undo != nil, "closed, it leaves at once, as before")
}

@MainActor @Test func theOnlyCopyOfAProjectAsksFirst() async throws {
    let home = try Home(), folder = try home.add(".gemini/antigravity/scratch/photo-sorter/index.html", "x").deletingLastPathComponent()
    home.ai.open()
    for _ in 0..<100 where home.ai.repos == nil { try await Task.sleep(for: .milliseconds(50)) }
    let project = try #require(home.ai.repos?.first)
    await home.trash.ask(project)
    let question = try #require(home.trash.question)
    #expect(question.risks == ["It has no Git history: this may be the only copy.", "The whole project goes, build files included."] && folder.isThere)
    #expect(question.text.hasSuffix("\nYou can put it all back until you empty the Trash."), "said once, for every question")
    question.go()
    #expect(!folder.isThere && home.ai.repos?.isEmpty == true)
    let undo = try #require(home.trash.note?.undo)
    undo()
    #expect(folder.isThere && home.ai.repos?.count == 1)
}

@MainActor @Test func aCommandLineToolGoesAndComesBack() async throws {
    let home = try Home(), file = try home.add(".local/bin/hugo", "#!/bin/sh\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    try FileManager.default.createSymbolicLink(at: home.url.appending(path: ".local/bin/tldr"), withDestinationURL: home.url.appending(path: "gone"))
    home.ai.open()
    for _ in 0..<100 where home.ai.programs == nil { try await Task.sleep(for: .milliseconds(50)) }
    let hugo = try #require(home.ai.programs?.first { $0.name == "hugo" }), link = try #require(home.ai.programs?.first { $0.name == "tldr" })
    home.trash.move(link.name, link.items, risks: link.risks)
    #expect(!link.file.isThere && home.trash.question == nil && home.ai.programs?.map(\.name) == ["hugo"])
    home.trash.move(hugo.name, hugo.items, risks: hugo.risks)
    let question = try #require(home.trash.question)
    #expect(file.isThere)
    question.go()
    #expect(!file.isThere && home.ai.programs?.isEmpty == true)
    let undo = try #require(home.trash.note?.undo)
    undo()
    #expect(file.isThere && home.ai.programs?.map(\.name) == ["hugo"])
}

@MainActor @Test func allOrNothing() throws {
    let home = try Home(), talk = try home.add("a.jsonl"), folder = try home.add("locked/b.jsonl").deletingLastPathComponent()
    home.trash.move("a", [talk, folder])
    #expect(home.exists("a.jsonl") && home.exists("locked/b.jsonl"))
    let note = try #require(home.trash.note)
    #expect(note.undo == nil && note.text.contains("permission"), "\(note.text)")
}

@MainActor @Test func comingBackNeverReplacesAnything() throws {
    let home = try Home(), file = try home.add("notes.txt", "old")
    home.trash.move("notes.txt", [file])
    try home.add("notes.txt", "new")
    let undo = try #require(home.trash.note?.undo)
    undo()
    #expect(try String(contentsOf: file, encoding: .utf8) == "new")
    #expect(home.trash.note != nil && home.trash.note?.undo == nil, "it says why")
}

@MainActor @Test func aFileAlreadyGoneOnlyLeavesTheList() throws {
    let home = try Home(), one = try home.add("one.mov"), two = try home.add("two.mov")
    home.read()
    home.trash.move("one.mov", [one])
    // A second click before the list has changed.
    home.trash.move("one.mov", [one])
    #expect(home.trash.note?.undo != nil, "the way back stays")
    try FileManager.default.removeItem(at: two)
    home.trash.move("two.mov", [two], risks: ["It is in use."])
    #expect(home.trash.question == nil && home.there.isEmpty)
}

@MainActor @Test func aListReadInTheMeantimeStays() throws {
    let home = try Home()
    try home.add("Applications/Paint.app/paint"); try home.add("film.mov")
    home.files.apps = HomeScan.apps(in: [home.url.appending(path: "Applications")])
    let app = URL(fileURLWithPath: try #require(home.files.apps?.first).path)
    home.trash.move("Paint", [app])
    #expect(home.files.apps!.isEmpty)
    home.read()
    let undo = try #require(home.trash.note?.undo)
    undo()
    #expect(home.files.apps!.count == 1 && home.there == ["film.mov"], "not read yet when the app left")
}

@MainActor @Test func theLastCopyStays() throws {
    let home = try Home()
    let paths = ["a.mov", "b/a copy.mov", "c/a copy 2.mov"]
    for path in paths { try home.add(path) }
    home.read()
    let group = home.files.copies![0]
    #expect(group.count == 3 && group.allSatisfy { $0.hasTwin(in: group) })
    home.trash.move("a.mov", [URL(fileURLWithPath: group[0].path)])
    #expect(home.files.copies![0].count == 2 && home.files.copies![0][0].group == group[0].group, "still the same line")
    // Another app wrote in one of them since they were compared.
    try home.add(paths[1], "something else")
    #expect(!group[2].hasTwin(in: group) && !group[1].hasTwin(in: group))
}

@Test func someAppsNeedAPassword() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID())"), files = FileManager.default
    defer { try? files.removeItem(at: folder) }
    for name in ["Mine.app", "Store.app"] { try files.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true) }
    try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.appending(path: "Store.app").path)
    let apps = Dictionary(uniqueKeysWithValues: HomeScan.apps(in: [folder]).map { (($0.path as NSString).lastPathComponent, $0.needsPassword) })
    #expect(apps == ["Mine.app": false, "Store.app": true])
}

@MainActor @Test func onlyTheLinkLeaves() throws {
    let home = try Home(), folder = try home.add("Developer/mine/SKILL.md", "x").deletingLastPathComponent()
    let link = home.url.appending(path: "mine"), lost = home.url.appending(path: "lost")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
    try FileManager.default.createSymbolicLink(at: lost, withDestinationURL: home.url.appending(path: "gone"))
    home.trash.move("mine", [link])
    #expect(!link.isThere && home.exists("Developer/mine/SKILL.md"))
    home.trash.move("lost", [lost])
    #expect(!lost.isThere, "a link that leads nowhere leaves too")
    let undo = try #require(home.trash.note?.undo)
    undo()
    #expect(lost.isThere)
}
