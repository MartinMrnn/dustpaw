import Foundation
import Security

/// The first minute: what Dustpaw does, then the folders macOS asks about. Until it is over, nothing reads them.
@MainActor @Observable
final class Welcome {
    enum Page: String, CaseIterable { case hello = "Welcome", files = "Files", dev = "AI and dev", calendar = "Calendar", folders = "Your folders" }
    /// What macOS was told about a folder.
    enum Door { case next, asking, open, closed }

    /// None when there is nothing to say.
    private(set) var pages: [Page]
    private(set) var index = 0
    private(set) var doors = [Door](repeating: .next, count: 3)
    /// macOS forgot what it was told: only the folders are left to show.
    let isUpdate: Bool

    var isOn: Bool { !pages.isEmpty }
    var page: Page { pages.indices.contains(index) ? pages[index] : .folders }
    var isAsking: Bool { doors.contains(.asking) }
    var isAnswered: Bool { !doors.contains { $0 == .next || $0 == .asking } }

    private let files: FilesModel, name: String, defaults: UserDefaults
    private let knock: @Sendable (String) -> Bool

    init(files: FilesModel, name: String = Welcome.name, defaults: UserDefaults = .standard, knock: @escaping @Sendable (String) -> Bool = Welcome.knock) {
        (self.files, self.name, self.defaults, self.knock) = (files, name, defaults, knock)
        let known = defaults.string(forKey: "knownAs")
        isUpdate = known != nil
        pages = known == nil ? Page.allCases : known != name && files.isAllowed ? [.folders] : []
        if pages.isEmpty { defaults.set(name, forKey: "knownAs") }
    }

    func go(_ to: Int) { if pages.indices.contains(to), !isAsking, !isAnswered { index = to } }

    /// One after the other: macOS asks, and waits for the answer.
    func ask() async {
        guard !isAsking, !isAnswered else { return }
        for (n, folder) in FilesModel.asked(in: files.home).enumerated() {
            doors[n] = .asking
            let isOpen = await Task.detached { [knock] in knock(folder) }.value
            // Already answered, it would be too fast to be seen.
            try? await Task.sleep(for: .milliseconds(250))
            doors[n] = isOpen ? .open : .closed
        }
        files.read()
    }
    /// The app opens without them. They are asked about again once a page needs them.
    func notNow() { files.leaveAlone(); end() }
    func end() { defaults.set(name, forKey: "knownAs"); pages = [] }

    /// What macOS keeps the answers under. Without a developer's signature, it is another one for each build.
    nonisolated static var name: String {
        var code: SecCode?, still: SecStaticCode?, rule: SecRequirement?, text: CFString?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code, SecCodeCopyStaticCode(code, [], &still) == errSecSuccess, let still else { return "" }
        guard SecCodeCopyDesignatedRequirement(still, [], &rule) == errSecSuccess, let rule, SecRequirementCopyString(rule, [], &text) == errSecSuccess else { return "" }
        return text as String? ?? ""
    }
    /// macOS asks at that moment, and only the first time. A folder that is not there is no refusal.
    nonisolated static func knock(_ folder: String) -> Bool {
        do { _ = try FileManager.default.contentsOfDirectory(atPath: folder); return true } catch { return (error as? CocoaError)?.code != .fileReadNoPermission }
    }
}
