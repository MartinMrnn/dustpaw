import Foundation

/// Mole's own protection list, borrowed for one run: Mole reads it once, when it starts.
/// The user's list is set aside whole, then put back. Every step can be cut short and repaired by `lower()`.
struct Shield {
    struct Failure: LocalizedError {
        var errorDescription: String? { "Couldn’t protect what you want to keep, so nothing was deleted. Scan again." }
    }
    private static let mark = "# Dustpaw: only for the time of one clean, removed afterwards."

    /// `simctl delete unavailable` is the one cleanup that ignores the list. Tools without simulators make Mole skip it.
    static let environment = ["DEVELOPER_DIR": "/Library/Developer/CommandLineTools"]

    private let list: URL, aside: URL

    /// `folder` is where Mole keeps its settings, next to the list of its last preview.
    init(folder: URL = .homeDirectory.appending(path: ".config/mole")) {
        list = folder.appending(path: "whitelist")
        aside = folder.appending(path: "whitelist.before-dustpaw")
    }

    /// Adds `paths` to what the user protects already.
    func raise(_ paths: [String]) async throws {
        lower()
        // A list replaces Mole's defaults instead of adding to them, so without one they have to be written down.
        let own = exists(list) ? try String(contentsOf: list, encoding: .utf8)
            : "# mole_whitelist_format=2\n" + (try await Mole.defaultProtections()).joined(separator: "\n")
        if exists(list) { try FileManager.default.moveItem(at: list, to: aside) }
        do { try Data(([Self.mark, own] + paths).joined(separator: "\n").appending("\n").utf8).write(to: list, options: .withoutOverwriting) }
        catch { lower(); throw error }
    }

    /// Puts the user's list back. Does nothing to a list Dustpaw did not write.
    func lower() {
        if let text = try? String(contentsOf: list, encoding: .utf8), text.hasPrefix(Self.mark) { try? FileManager.default.removeItem(at: list) }
        if !exists(list), exists(aside) { try? FileManager.default.moveItem(at: aside, to: list) }
    }

    /// True for a broken link too, unlike `fileExists`.
    private func exists(_ url: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil }
}
