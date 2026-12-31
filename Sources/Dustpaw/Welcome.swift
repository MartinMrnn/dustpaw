import Foundation
import Security

/// The first minute: what Dustpaw does, then the folders macOS asks about. Until it is over, nothing reads them.
@MainActor @Observable
final class Welcome {
    enum Page: String, CaseIterable { case hello = "Welcome", files = "Files", dev = "AI and dev", updates = "Updates", calendar = "Calendar", menuBar = "Menu bar", folders = "Your folders" }
    /// What macOS was told.
    enum Door { case next, asking, open, closed }
    /// One question of macOS, and why Dustpaw needs a yes.
    struct Gate: Sendable { let name: String, why: String, room: Room, paths: [String] }

    /// None when there is nothing to say.
    private(set) var pages: [Page]
    private(set) var index = 0
    let gates: [Gate]
    /// One for each gate.
    private(set) var doors: [Door]
    /// macOS forgot what it was told: only the folders are left to show.
    let isUpdate: Bool

    /// The pages stay once it is over: they are still seen on their way out.
    private(set) var isOn: Bool
    /// From the menu: without the folders, macOS is asked nothing and no answer changes.
    var isReplay: Bool { !pages.contains(.folders) }
    var page: Page { pages.indices.contains(index) ? pages[index] : .folders }
    var isAsking: Bool { doors.contains(.asking) }
    var isAnswered: Bool { !doors.contains { $0 == .next || $0 == .asking } }

    private let files: FilesModel, name: String, defaults: UserDefaults
    private let knock: @Sendable (String) -> Bool

    init(files: FilesModel, name: String = Welcome.name, defaults: UserDefaults = .standard, knock: @escaping @Sendable (String) -> Bool = Welcome.knock) {
        (self.files, self.name, self.defaults, self.knock) = (files, name, defaults, knock)
        gates = Self.gates(in: files.home)
        doors = gates.map { _ in .next }
        let known = defaults.string(forKey: "knownAs")
        isUpdate = known != nil
        let pages: [Page] = known == nil ? Page.allCases : known != name && files.isAllowed ? [.folders] : []
        self.pages = pages
        isOn = !pages.isEmpty
        if pages.isEmpty { defaults.set(name, forKey: "knownAs") }
    }

    func replay() {
        guard !isOn else { return }
        (pages, index, isOn) = (Page.allCases.filter { $0 != .folders }, 0, true)
        // Answered, they would hold the pages where they are.
        doors = gates.map { _ in .next }
    }

    func go(_ to: Int) { if pages.indices.contains(to), !isAsking, !isAnswered { index = to } }

    /// One after the other: macOS asks, and waits for the answer.
    func ask() async {
        guard !isReplay, !isAsking, !isAnswered else { return }
        for (n, gate) in gates.enumerated() {
            doors[n] = .asking
            let isOpen = await Task.detached { [knock] in gate.paths.map(knock).allSatisfy { $0 } }.value
            // Already answered, it would be too fast to be seen.
            try? await Task.sleep(for: .milliseconds(250))
            doors[n] = isOpen ? .open : .closed
        }
        files.read()
    }
    /// The app opens without them. They are asked about again once a page needs them.
    func notNow() { if !isReplay { files.leaveAlone() }; end() }
    func end() { if !isReplay { defaults.set(name, forKey: "knownAs") }; isOn = false }

    /// What macOS keeps the answers under. Without a developer's signature, it is another one for each build.
    nonisolated static var name: String {
        var code: SecCode?, still: SecStaticCode?, rule: SecRequirement?, text: CFString?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code, SecCodeCopyStaticCode(code, [], &still) == errSecSuccess, let still else { return "" }
        guard SecCodeCopyDesignatedRequirement(still, [], &rule) == errSecSuccess, let rule, SecRequirementCopyString(rule, [], &text) == errSecSuccess else { return "" }
        return text as String? ?? ""
    }
    /// Three folders, then the libraries this Mac has. Only their names are read, in the folder above: macOS asks as soon as someone looks at one of them.
    nonisolated static func gates(in home: URL) -> [Gate] {
        let asked = FilesModel.asked(in: home)
        func libraries(_ folder: String, _ isOne: (String) -> Bool) -> [String] {
            let folder = home.appending(path: folder).path
            return names(in: folder).filter(isOne).sorted().map { folder + "/" + $0 }
        }
        // The name of the first one follows the language of the Mac.
        let photos = libraries("Pictures") { $0.hasSuffix(".photoslibrary") }, music = libraries("Music") { $0 == "Music" } + libraries("Movies") { $0 == "TV" }
        return [Gate(name: "Desktop", why: "To find what was left there.", room: .desktop, paths: [asked[0]]),
                Gate(name: "Documents", why: "To find what you have not opened for 6 months.", room: .documents, paths: [asked[1]]),
                Gate(name: "Downloads", why: "To find what you no longer need.", room: .downloads, paths: [asked[2]]),
                Gate(name: "Photos", why: "To weigh it. No picture is opened.", room: .pictures, paths: photos),
                Gate(name: "Music and TV", why: "To weigh your songs and films.", room: .music, paths: music)].filter { !$0.paths.isEmpty }
    }
    /// Not with `FileManager`: a test can tell that this one reads the names, and nothing else.
    nonisolated private static func names(in folder: String) -> [String] {
        guard let list = opendir(folder) else { return [] }
        defer { closedir(list) }
        var names: [String] = []
        while let one = readdir(list) { names.append(withUnsafePointer(to: &one.pointee.d_name) { String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self)) }) }
        return names
    }
    /// macOS asks at that moment, and only the first time. A folder that is not there is no refusal.
    nonisolated static func knock(_ folder: String) -> Bool {
        do {
            // For Music and TV, macOS guards what is inside, not the folder itself.
            let guarded = try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".musiclibrary") || $0.hasSuffix(".tvlibrary") || $0 == "Media.localized" }
            return guarded.map { knock(folder + "/" + $0) }.allSatisfy { $0 }
        } catch { return (error as? CocoaError)?.code != .fileReadNoPermission }
    }
}
