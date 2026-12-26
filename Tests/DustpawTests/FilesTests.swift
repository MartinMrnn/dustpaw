import Foundation
import Testing
@testable import Dustpaw

/// A made-up home folder, gone at the end of the test.
private final class Home {
    let url = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())")
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func add(_ path: String, _ size: Int = 1_100_000, fill: UInt8 = 1, tail: UInt8? = nil) throws -> URL {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = Data(repeating: fill, count: size)
        if let tail { data[size - 1] = tail }
        try data.write(to: file)
        return file
    }
    func names(_ items: [FileItem]) -> [String] { items.map { String($0.path.dropFirst(url.path.count + 1)) } }
}

@Test func theScanKeepsToTheHomeFolder() throws {
    let home = try Home()
    for path in ["Movies/film.mov", ".tool/model.bin", "Library/cache.db", "Applications/Toy.app/toy", ".Trash/gone.zip", "site/node_modules/lib.js", "site/.git/pack", "Work/Library/kept.pdf"] { try home.add(path) }
    try home.add("small.txt", 10)
    let scan = HomeScan.read(home.url)
    #expect(Set(home.names(scan.items)) == ["Movies/film.mov", ".tool/model.bin", "Work/Library/kept.pdf"])
    #expect(home.names(scan.items.filter(\.isHidden)) == [".tool/model.bin"])
    #expect(scan.refused.isEmpty)
}

@Test func aPackageIsOneItem() throws {
    let home = try Home()
    try home.add("Notes.rtfd/a.png", 700_000); try home.add("Notes.rtfd/more/b.png", 700_000); try home.add("after.mov")
    let scan = HomeScan.read(home.url)
    #expect(home.names(scan.items) == ["Notes.rtfd", "after.mov"])
    #expect(scan.items[0].isPackage && scan.items[0].size >= 1_400_000)
    #expect(HomeScan.copies(in: scan.items).isEmpty)
}

@Test func theBiggestComeFirst() throws {
    let home = try Home()
    for n in 0..<105 { try home.add("f\(n)", 1_000_000 + n * 8192) }
    let scan = HomeScan.read(home.url)
    #expect(scan.items.count == 105 && home.names(Array(scan.items.prefix(2))) == ["f104", "f103"])
}

@Test func anUnzippedFileIsNotOld() throws {
    let home = try Home()
    let file = try home.add("unzipped.pdf"), long = Date.now - 900 * 86400
    try FileManager.default.setAttributes([.modificationDate: long, .creationDate: long], ofItemAtPath: file.path)
    let item = try #require(HomeScan.read(home.url).items.first)
    #expect(abs(item.used.timeIntervalSinceNow) < 60, "it arrived today, whatever its author's date")
    #expect(abs(item.changed.timeIntervalSince(long)) < 60, "but it was not changed then")
}

@Test func aRefusedFolderIsNamedAndTheRestIsListed() throws {
    let home = try Home()
    try home.add("Locked/secret.mov"); try home.add("Album.rtfd/inside/photo.png", 2_000_000); try home.add("open.mov")
    let locked = ["Locked", "Album.rtfd/inside"].map { home.url.appending(path: $0).path }
    for path in locked { try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path) }
    defer { for path in locked { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) } }
    let scan = HomeScan.read(home.url)
    #expect(home.names(scan.items) == ["open.mov"])
    #expect(scan.refused.map(\.path) == ["Album.rtfd", "Locked"].map { home.url.appending(path: $0).path })
    #expect(scan.refused.allSatisfy { !$0.isProtected }, "macOS had no part in it")
}

@Test func onlyTheSameContentIsACopy() throws {
    let home = try Home()
    let one = try home.add("photo.jpg", 1_200_000, fill: 7)
    try home.add("Desktop/photo copy.jpg", 1_200_000, fill: 7)
    try home.add("same size.jpg", 1_200_000, fill: 8)
    try home.add("same start.jpg", 1_200_000, fill: 7, tail: 0)
    try home.add("alone.mov", 3_000_000)
    try FileManager.default.linkItem(at: one, to: home.url.appending(path: "zz second name.jpg"))
    var compared = 0
    let copies = HomeScan.copies(in: HomeScan.read(home.url).items) { compared = $0 }
    #expect(copies.map(home.names) == [["photo.jpg", "Desktop/photo copy.jpg"]])
    #expect(compared == 4)
}

@Test func aFileNobodyOpenedHasNoDate() throws {
    let home = try Home(), file = try home.add("new.pdf", 10)
    #expect(HomeScan.lastOpened(file.path) == nil)
    #expect(FileManager.default.fileExists(atPath: home.url.appending(path: "new.pdf").path), "nil because nobody opened it, not because it is gone")
}

@Test func programsAndScriptsAreNotOpened() throws {
    let home = try Home()
    let program = try home.add("tool", 10)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    #expect(!HomeScan.canOpen(program.path))
    #expect(try !HomeScan.canOpen(home.add("run.command", 10).path) && !HomeScan.canOpen(home.add("run.sh", 10).path) && !HomeScan.canOpen(home.add("run.terminal", 10).path))
    #expect(try HomeScan.canOpen(home.add("lease.pdf", 10).path))
}

@Test func appsAreFoundOneFolderDeepWithoutLinks() throws {
    let home = try Home()
    try home.add("Paint.app/Contents/MacOS/paint"); try home.add("Suite/Draw.app/draw"); try home.add("Suite/Deep/Far.app/far"); try home.add("readme.txt", 10)
    try FileManager.default.createSymbolicLink(at: home.url.appending(path: "Linked.app"), withDestinationURL: home.url.appending(path: "Paint.app"))
    let apps = HomeScan.apps(in: [home.url, home.url.appending(path: "not there")])
    #expect(Set(apps.map { ($0.path as NSString).lastPathComponent }) == ["Paint.app", "Draw.app"])
    #expect(apps.allSatisfy { $0.size >= 1_100_000 }, "worked out here when Spotlight does not know")
}

/// An update of macOS puts the apps back one after the other, in less than a minute.
@Test func anUpdateOfTheSystemIsNotTheDayAppsArrived() {
    func at(_ day: Double, _ second: Double = 0) -> Date { Date(timeIntervalSince1970: 1_700_000_000 + day * 86400 + second) }
    let update = (0..<6).map { at(20, Double($0) * 7) }, all = update + [at(20, 4000), at(12)]
    func day(_ added: Date, _ changed: Date, _ created: Date) -> Date { AppItem.arrival(added, among: all, changed: changed, created: created) }
    #expect(update.allSatisfy { day($0, at(9), at(3)) == at(9) }, "their last update")
    #expect(day(update[0], at(1), at(3)) == at(3), "a maker may date an app before it was installed")
    #expect(day(update[0], at(21), at(3)) == at(21) && day(update[0], update[0], update[0]) == update[0], "really changed since, or copied together that day")
    #expect(day(at(20, 4000), at(9), at(3)) == at(20, 4000) && day(at(12), at(9), at(3)) == at(12), "alone, it did arrive")
}

@Test func theListSearchesFiltersAndSorts() {
    let listing = Listing(title: "", summary: "", value: "", empty: .init(icon: .copy, title: "", text: ""), entries: [
        Entry(id: "a", name: "b10.mov", detail: "Movies", value: "x", order: 2, size: 5, filters: ["Visible"], tools: [.codex]),
        Entry(id: "b", name: "B2.mov", detail: ".cache", order: 3, size: nil, filters: ["Hidden"]),
        Entry(id: "c", name: "été.pdf", detail: "Documents", size: 9, filters: ["Visible"], isFlagged: true),
    ])
    func ids(_ search: String = "", _ filter: String? = nil, _ column: Listing.Column = .size, _ ascending: Bool = false) -> String {
        listing.shown(search: search, filter: filter, by: column, ascending: ascending).map(\.id).joined()
    }
    #expect(ids() == "cab" && ids("", nil, .size, true) == "acb", "an unknown size stays last")
    #expect(ids("", nil, .value) == "bac" && ids("", nil, .name, true) == "bac")
    #expect(ids("ete") == "c" && ids(" movies ") == "a" && ids("zzz").isEmpty)
    #expect(ids("", "Hidden") == "b" && ids("mov", "Visible") == "a")
    #expect(ids("codex") == "a", "a tool is only a logo on the line, and still a word to look for")
    #expect(listing.shown(search: "", filter: nil, flaggedOnly: true, by: .size, ascending: false).map(\.id) == ["c"])
}

@Test func datesFitInAColumn() throws {
    let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 9)))
    #expect(shortDay(now, now: now) == "Today")
    #expect(shortDay(now - 86400, now: now) == "Yesterday")
    #expect(shortDay(now - 40 * 86400, now: now) == "Jan 20")
    #expect(shortDay(now - 400 * 86400, now: now) == "Jan 25, 2025")
}

@MainActor @Test func aDeletedFileLeavesTheLists() throws {
    let home = try Home()
    let first = try home.add("a.mov"), files = FilesModel(home: home.url)
    try home.add("b/a copy.mov")
    files.scan = HomeScan.read(home.url); files.copies = HomeScan.copies(in: files.scan!.items)
    #expect(files.scan!.items.count == 2 && files.copies!.count == 1)
    try FileManager.default.removeItem(at: first)
    files.forget([first.path])
    #expect(home.names(files.scan!.items) == ["b/a copy.mov"] && files.copies!.isEmpty && files.twice?.count == 0)
    #expect(files.folder(of: files.scan!.items[0].path) == "b" && files.folder(of: first.path) == "Home folder")
}

@MainActor @Test func theFilesAreReadOnceForBothQuestions() async throws {
    let home = try Home()
    try home.add("a.mov"); try home.add("b.mov")
    let files = FilesModel(home: home.url)
    files.open(); files.cut = .twice
    for _ in 0..<500 where files.copies == nil { try await Task.sleep(for: .milliseconds(10)) }
    let date = files.scan!.date
    #expect(files.copies!.count == 1 && files.twice?.parts.map(\.name) == ["Videos"])
    files.cut = .all; files.open(); try await Task.sleep(for: .milliseconds(100))
    #expect(files.scan!.date == date, "fresh enough")
}

@Test func anyFileSaysWhenItCameAndWhenItServed() throws {
    let home = try Home()
    try home.add("a.mov")
    let item = HomeScan.read(home.url).items[0], today = date(.now)
    #expect(dates(item).map(\.name) == ["Created", "Last change", "Last opened"], "it was added the day it was created")
    #expect(dates(item)[0].value == today && dates(item)[1].value == today)
}

@MainActor @Test func anAllowedFolderIsReadOnTheWayBack() async throws {
    let home = try Home(), folder = home.url.appending(path: "Documents").path
    try home.add("Documents/a.mov")
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder)
    let files = FilesModel(home: home.url)
    files.scan = HomeScan.read(home.url)
    files.comeBack(); #expect(files.scan!.items.isEmpty && files.scan!.refused.count == 1)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder)
    files.comeBack()
    for _ in 0..<500 where files.scan!.items.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    #expect(files.scan!.items.count == 1 && files.scan!.refused.isEmpty)
}

@Test func aHomeFolderBehindALinkIsRead() throws {
    let home = try Home(), place = try Home()
    try home.add("a.mov")
    let link = place.url.appending(path: "me")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: home.url)
    #expect(HomeScan.read(link).items.map(\.path) == [link.path + "/a.mov"])
}

@Test func typeScriptIsNotAFilm() throws {
    #expect(FileKind("ts", size: 4000) == .developer && FileKind("mts", size: 4000) == .developer)
    #expect(FileKind("mts", size: 80_000_000) == .videos && FileKind("mov", size: 10) == .videos)
}
