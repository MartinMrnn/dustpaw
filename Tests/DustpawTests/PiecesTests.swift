import Foundation
import Testing
@testable import Dustpaw

/// A made-up Mac, gone at the end of the test.
private final class Mac {
    let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "mac-\(UUID())")
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    func add(_ path: String, _ size: Int = 1_100_000) throws {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: size).write(to: file)
    }
    /// "project shop-app", "build shop-app/node_modules in shop-app".
    func words(_ pieces: [Piece]) -> [String] {
        func short(_ path: String) -> String { String(path.dropFirst(url.path.count + 1)) }
        return pieces.map { "\($0.kind.rawValue) \(short($0.path))" + ($0.inside.map { " in \(short($0))" } ?? "") }.sorted()
    }
}

@Test func aProjectIsOnePieceAndItsBuildsAreOthers() throws {
    let mac = try Mac()
    for path in ["shop-app/.git/pack", "shop-app/film.mov", "shop-app/package.json", "shop-app/node_modules/a/package.json", "shop-app/node_modules/a/node_modules/b.js",
                 "shop-app/web/target/out.bin", "tool/.build/out.o", "tool/Package.swift", "alone.mov"] { try mac.add(path) }
    try mac.add("shop-app-login/.git", 40); try mac.add("shop-app-login/cover.png"); try mac.add("rust/deep/CACHEDIR.TAG", 40); try mac.add("rust/deep/lib.a")
    let pieces = HomeScan.read(mac.url).pieces
    #expect(mac.words(pieces) == ["build rust/deep", "build shop-app/node_modules in shop-app", "build tool/.build", "file alone.mov", "file tool/Package.swift", "project shop-app", "project shop-app-login"])
    let app = try #require(pieces.first { $0.path.hasSuffix("/shop-app") }), modules = try #require(pieces.first { $0.path.hasSuffix("node_modules") })
    #expect(app.bytes >= 4_400_000 && app.bytes < 4_600_000, "“target” without a project file next to it is work, not a build")
    #expect(modules.bytes >= 2_200_000 && modules.bytes < 2_300_000, "and is not counted twice")
}

@Test func smallFilesWeighInTheirPiece() throws {
    let mac = try Mac()
    for n in 0..<300 { try mac.add("app/node_modules/\(n).js", 5000) }
    try mac.add("app/package.json", 10); try mac.add("note.txt", 5000)
    let pieces = HomeScan.read(mac.url).pieces
    #expect(mac.words(pieces) == ["build app/node_modules"], "a small file alone is no piece")
    #expect(pieces[0].bytes == 300 * 8192)
}

@Test func hiddenFoldersAndPackagesArePieces() throws {
    let mac = try Mac()
    for path in [".claude/projects/talk.jsonl", ".codex/worktrees/one/shop/main.bin", "Notes.rtfd/a.png", "Library/x", "Applications/Toy.app/toy", ".Trash/gone.zip"] { try mac.add(path) }
    try mac.add(".codex/worktrees/one/shop/.git", 40); try mac.add("Small.rtfd/a.png", 10)
    let pieces = HomeScan.read(mac.url).pieces
    #expect(mac.words(pieces) == ["file Notes.rtfd", "project .codex/worktrees/one/shop in .codex", "tool .claude", "tool .codex"])
    #expect(pieces.first { $0.kind == .file }?.sort == .documents)
}

@Test func eachFolderOfAPlaceIsAPiece() throws {
    let mac = try Mac()
    for path in ["tmp/claude-501/shop/talk-1/a.bin", "tmp/claude-501/shop/talk-2/repo/b.bin", "tmp/claude-501/shop/talk-2/c.bin", "tmp/other/deep/d.bin", "tmp/loose.zip"] { try mac.add(path) }
    try mac.add("tmp/claude-501/shop/talk-2/repo/.git", 40)
    let pieces = Place(folder: mac.url.appending(path: "tmp"), kind: .temporary).read()
    #expect(mac.words(pieces) == ["file tmp/loose.zip", "project tmp/claude-501/shop/talk-2/repo in tmp/claude-501/shop/talk-2", "temporary tmp/claude-501/shop/talk-1", "temporary tmp/claude-501/shop/talk-2", "temporary tmp/other"])
    #expect(pieces.allSatisfy { abs($0.added.timeIntervalSinceNow) < 60 })
    #expect(Place(folder: mac.url.appending(path: "not there"), kind: .cache).read().isEmpty)
    let link = mac.url.appending(path: "link")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: mac.url.appending(path: "tmp"))
    #expect(Place(folder: link, kind: .temporary).read().count == pieces.count, "/tmp itself is a link")
}

@Test func aFolderThatCannotBeReadChangesNothingElse() throws {
    let mac = try Mac()
    for path in ["a/.git/x", "a/locked/secret.bin", "a/open.bin", "b/film.mov"] { try mac.add(path) }
    let locked = mac.url.appending(path: "a/locked").path
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked) }
    #expect(mac.words(HomeScan.read(mac.url).pieces) == ["file b/film.mov", "project a"])
    let place = Place(folder: mac.url, kind: .temporary).read()
    #expect(mac.words(place) == ["temporary a", "temporary b"] && place.filter(\.hasGit).map(\.path) == [mac.url.path + "/a"], "a repo is never taken for a plain temporary folder")
}

/// macOS asks the person before anyone reads what Music and TV keep in Caches.
@Test func applesOwnFoldersAreLeftAlone() throws {
    let mac = try Mac(), caches = mac.url.appending(path: "Caches")
    for path in ["Caches/com.apple.Music/a.bin", "Caches/com.apple.TV/deep/b.bin", "Caches/com.example.app/c.bin"] { try mac.add(path) }
    #expect(mac.words(Place(folder: caches, kind: .cache).read()) == ["cache Caches/com.example.app"])
    let weight = Place.weight(of: caches)
    #expect(weight >= 1_100_000 && weight < 1_200_000)
}

@MainActor @Test func theLastReadingOpensThePageAtOnce() async throws {
    let mac = try Mac(), file = mac.url.appending(path: "Library/reading.json"), place = Place(folder: mac.url.appending(path: "Library/Caches"), kind: .cache)
    try mac.add("a.mov"); try mac.add("b.mov"); try mac.add("Library/Caches/web/x")
    let name = "files-\(UUID())", defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    func model() -> FilesModel { FilesModel(home: mac.url, places: [place], file: file, defaults: defaults) }
    let first = model()
    first.open(.large)
    for _ in 0..<500 where !FileManager.default.fileExists(atPath: file.path) { try await Task.sleep(for: .milliseconds(10)) }
    let date = try #require(first.scan?.date)
    #expect(mac.words(first.scan!.pieces) == ["file a.mov", "file b.mov"] && mac.words(first.hidden!.pieces) == ["cache Library/Caches/web"])
    try FileManager.default.removeItem(at: mac.url.appending(path: "a.mov"))
    let second = model()
    second.open(.large)
    for _ in 0..<500 where second.scan == nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(abs(second.scan!.date.timeIntervalSince(date)) < 1, "read once")
    #expect(second.scan!.large.count == 1 && second.scan!.pieces.count == 1 && second.hidden!.pieces.count == 1, "without what has gone")
}
