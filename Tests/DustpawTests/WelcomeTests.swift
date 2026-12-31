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
    welcome.go(1); welcome.go(6); welcome.go(7); #expect(welcome.page == .folders)
    #expect(mac.knocks.names.isEmpty && !files.isAllowed, "nothing is read before the answer")
    // Left in the middle, it starts again.
    let again = mac.launch("one").0; #expect(again.pages.count == 7)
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

/// From the menu: the same pages without the last one, and what was answered stays.
@MainActor @Test func theReplayAsksNothingAndKeepsTheAnswers() async throws {
    let mac = try Mac(), (welcome, files) = mac.launch("one", refused: "Documents")
    welcome.go(2); welcome.replay()
    #expect(welcome.page == .dev && !welcome.isReplay, "the first one goes on")
    await welcome.ask(); welcome.end()
    mac.defaults.set("another", forKey: "knownAs")
    welcome.replay()
    #expect(welcome.isOn && welcome.isReplay && welcome.page == .hello && welcome.pages == Array(Welcome.Page.allCases.dropLast()))
    welcome.go(5); #expect(welcome.page == .menuBar, "the answers of the first time do not hold it")
    welcome.go(6); #expect(welcome.page == .menuBar)
    await welcome.ask(); welcome.notNow()
    #expect(!welcome.isOn && files.isAllowed && mac.knocks.names.count == 3 && mac.defaults.string(forKey: "knownAs") == "another")
    welcome.replay(); #expect(welcome.isOn && welcome.page == .hello, "from the start, each time")
    welcome.end(); #expect(!welcome.isOn && mac.defaults.string(forKey: "knownAs") == "another")
}

/// Refused, the folders stay refused. Nothing to say at launch: it plays all the same.
@MainActor @Test func theReplayDoesNotReadWhatWasRefused() throws {
    let mac = try Mac(), (first, _) = mac.launch("one"); first.notNow()
    let (welcome, files) = mac.launch("one")
    #expect(!welcome.isOn && !files.isAllowed)
    welcome.replay(); #expect(welcome.isOn && welcome.isReplay && welcome.pages.count == 6)
    welcome.end(); #expect(!welcome.isOn && !files.isAllowed && mac.knocks.names.isEmpty)
}

@MainActor @Test func photosAndMusicAreAskedWithTheFoldersWhenThereAreSome() async throws {
    let mac = try Mac()
    // As in a French macOS.
    for path in ["Pictures/Photothèque.photoslibrary", "Pictures/Holidays", "Music/Music/Media.localized"] { try FileManager.default.createDirectory(at: mac.home.appending(path: path), withIntermediateDirectories: true) }
    let (welcome, files) = mac.launch("one", refused: ".photoslibrary")
    #expect(welcome.gates.map(\.name) == ["Desktop", "Documents", "Downloads", "Photos", "Music and TV"])
    #expect(mac.knocks.names.isEmpty && !files.isAllowed)
    await welcome.ask()
    #expect(mac.knocks.names == ["Desktop", "Documents", "Downloads", "Photothèque.photoslibrary", "Music"])
    #expect(welcome.doors == [.open, .open, .open, .closed, .open])
}

/// macOS asks as soon as someone looks at a library: before the click, only the names above it are read.
@Test func theLibrariesAreLeftAloneBeforeTheClick() throws {
    let home = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())"), folders = ["Music", "Movies", "Pictures"].map { home.appending(path: $0) }
    for path in ["Music/Music", "Movies/TV", "Pictures/Photos Library.photoslibrary"] { try FileManager.default.createDirectory(at: home.appending(path: path), withIntermediateDirectories: true) }
    // Their names can be read, and nothing can be asked about them.
    for folder in folders { try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: folder.path) }
    defer { for folder in folders { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }; try? FileManager.default.removeItem(at: home) }
    #expect(!home.appending(path: "Music/Music").isThere)
    #expect(Welcome.gates(in: home).map(\.name) == ["Desktop", "Documents", "Downloads", "Photos", "Music and TV"] && Welcome.gates(in: home).last?.paths.count == 2)
}

@Test func aFolderThatIsNotThereIsNoRefusal() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "door-\(UUID())")
    #expect(Welcome.knock(folder.path))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path); try? FileManager.default.removeItem(at: folder) }
    #expect(Welcome.knock(folder.path))
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
    #expect(!Welcome.knock(folder.path))
    // The folder of Music opens, its library does not.
    let music = folder.deletingLastPathComponent().appending(path: "music-\(UUID())"), library = music.appending(path: "Music Library.musiclibrary")
    try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.path); try? FileManager.default.removeItem(at: music) }
    #expect(Welcome.knock(music.path))
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: library.path)
    #expect(!Welcome.knock(music.path))
}

@Test func theLastPageIsOneColumn() {
    for size in [CGSize(width: 1080, height: 770), CGSize(width: 940, height: 680), CGSize(width: 1500, height: 1000)] {
        for doors in 3...5 {
            let rows = DoorsView.height(doors), among = WelcomeSet(size: size, doors: doors, isAlone: false), alone = WelcomeSet(size: size, doors: doors, isAlone: true)
            #expect(among.button == WelcomeSet(size: size, doors: 3, isAlone: false).button, "the button stays from page to page")
            for set in [among, alone] {
                let feet = set.top + set.cat, words = set.said - WelcomeSet.words / 2, last = set.list + rows / 2
                #expect(set.top >= 20 && words - feet >= 8, "\(size) \(doors)")
                #expect(set.list - rows / 2 - set.said - WelcomeSet.words / 2 >= 12 && set.button - 16 - last >= 16, "\(size) \(doors)")
                #expect(set.button + 16 < Double(size.height) - 60, "\(size) \(doors)")
            }
            let below = Double(size.height) - alone.button - 16
            #expect(abs(alone.top - below) < 1, "on its own, it has the middle")
        }
    }
}
