import Foundation
import Testing
@testable import Dustpaw

/// Which folders were read, from any thread.
private final class Knocks: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [String] = []
    var names: [String] { lock.withLock { all } }
    func add(_ folder: String) { lock.withLock { all.append((folder as NSString).lastPathComponent) } }
}
@MainActor private struct Mac {
    let defaults = UserDefaults(suiteName: "welcome-\(UUID())")!, knocks = Knocks()
    let home = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())")
    init() throws { try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true) }
    func launch(_ name: String, refused: String = "") -> (Welcome, FilesModel) {
        let files = FilesModel(home: home, defaults: defaults), knocks = knocks
        return (Welcome(files: files, name: name, defaults: defaults) { knocks.add($0); return !$0.hasSuffix(refused) || refused.isEmpty }, files)
    }
}

@MainActor @Test func theFirstTimeShowsEverythingThenAsks() async throws {
    let mac = try Mac(), (welcome, files) = mac.launch("one", refused: "Documents")
    #expect(welcome.pages == Welcome.Page.allCases && !welcome.isUpdate && welcome.page == .hello)
    welcome.go(-1); #expect(welcome.index == 0)
    welcome.go(1); welcome.go(4); welcome.go(5); #expect(welcome.page == .folders)
    #expect(mac.knocks.names.isEmpty && !files.isAllowed, "nothing is read before the answer")
    // Left in the middle, it starts again.
    let again = mac.launch("one").0; #expect(again.pages.count == 5)
    await welcome.ask()
    #expect(mac.knocks.names == ["Desktop", "Documents", "Downloads"])
    #expect(welcome.doors == [.open, .closed, .open] && welcome.isAnswered && files.isAllowed)
    welcome.go(0); #expect(welcome.page == .folders, "it is answered")
    await welcome.ask(); #expect(mac.knocks.names.count == 3, "once")
    welcome.end()
    let next = mac.launch("one").0; #expect(!welcome.isOn && !next.isOn, "the next time, nothing")
}

@MainActor @Test func afterAnUpdateOnlyTheFoldersAreShown() async throws {
    let mac = try Mac(), (first, _) = mac.launch("one")
    await first.ask(); first.end()
    let (welcome, files) = mac.launch("two")
    #expect(welcome.pages == [.folders] && welcome.isUpdate && files.isAllowed)
    // Without the folders, the app opens anyway, and asks nothing.
    welcome.notNow()
    #expect(!welcome.isOn && !files.isAllowed && mac.knocks.names.count == 3)
    let same = mac.launch("two").0; #expect(!same.isOn)
    // Nothing would be read: there is nothing to say, this time and the next.
    let third = mac.launch("three").0; #expect(!third.isOn)
    let back = mac.launch("three").0; #expect(!back.isOn && mac.defaults.string(forKey: "knownAs") == "three")
}

@Test func aFolderThatIsNotThereIsNoRefusal() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "door-\(UUID())")
    #expect(Welcome.knock(folder.path))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path); try? FileManager.default.removeItem(at: folder) }
    #expect(Welcome.knock(folder.path))
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
    #expect(!Welcome.knock(folder.path))
}
