import Foundation

/// Keeps Dustpaw in the menu bar, now and at each login. With a file that macOS reads at login: its newer way wants a developer's signature, and fails without a word.
@MainActor @Observable
final class Keeper {
    nonisolated static let name = "local.dustpaw.menu"
    private(set) var isOn: Bool
    private var isTurning = false
    var failure: String?
    private let program: String, build: String, file: URL
    private let launchctl: @Sendable ([String]) async -> Bool

    init(app: URL = Bundle.main.bundleURL, build: String = Welcome.name, folder: URL = .libraryDirectory.appending(path: "LaunchAgents"),
         launchctl: @escaping @Sendable ([String]) async -> Bool = { (try? await Mole.output($0, executable: "/bin/launchctl")) != nil }) {
        // Homebrew has a folder for each version, and a link that stays.
        let app = app.path.replacing(/\/Cellar\/([^\/]+)\/[^\/]+\//) { "/opt/\($0.1)/" }
        program = app + "/Contents/Helpers/DustpawMenu.app/Contents/MacOS/DustpawMenu"
        (self.build, self.launchctl) = (build, launchctl)
        file = folder.appending(path: Self.name + ".plist")
        isOn = FileManager.default.fileExists(atPath: file.path)
    }

    /// After an update, or in another folder, the old one is still there.
    func refresh() async {
        guard isOn, let old = NSDictionary(contentsOf: file), !old.isEqual(to: agent) else { return }
        await turn(on: true)
    }

    func turn(on: Bool) async {
        guard !isTurning else { return }
        // The switch moves at once.
        (isTurning, isOn) = (true, on)
        defer { isTurning = false }
        let user = "gui/\(getuid())"
        failure = nil
        _ = await launchctl(["bootout", "\(user)/\(Self.name)"])
        if on {
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try PropertyListSerialization.data(fromPropertyList: agent, format: .xml, options: 0).write(to: file, options: .atomic)
                // The old one may take a moment to go.
                for _ in 0..<10 {
                    if await launchctl(["bootstrap", user, file.path]) { return }
                    try await Task.sleep(for: .milliseconds(200))
                }
                failure = "macOS did not start Dustpaw in the menu bar."
            } catch { failure = error.localizedDescription }
        }
        try? FileManager.default.removeItem(at: file)
        isOn = false
    }

    private var agent: [String: Any] {
        ["Label": Self.name, "ProgramArguments": [program], "RunAtLoad": true, "LimitLoadToSessionType": "Aqua", "ProcessType": "Interactive", "AssociatedBundleIdentifiers": ["local.dustpaw"],
         // Not for macOS: it tells an update from the same version.
         "DustpawBuild": build]
    }
}
