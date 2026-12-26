import Foundation

/// Starts an installer directly: no shell, no password.
struct Starter: Sendable {
    let home: URL, root: URL

    /// Next to what it installed first, since there can be two Homebrews.
    private func folders(for file: URL?) -> [URL] {
        let own = file.flatMap { file in ["/Cellar/", "/lib/node_modules/"].lazy.compactMap { file.path.range(of: $0) }.first.map { URL(fileURLWithPath: String(file.path[..<$0.lowerBound])).appending(path: "bin") } }
        let nodes = home.appending(path: ".nvm/versions/node"), versions = ((try? FileManager.default.contentsOfDirectory(atPath: nodes.path)) ?? []).sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        return [own].compactMap { $0 } + [".local/bin", ".cargo/bin", ".bun/bin", "Library/pnpm", "Library/pnpm/bin", ".npm-global/bin"].map { home.appending(path: $0) } + ["opt/homebrew/bin", "usr/local/bin"].map { root.appending(path: $0) } + versions.map { nodes.appending(path: $0 + "/bin") }
    }
    func find(_ name: String, for file: URL?) -> URL? { folders(for: file).map { $0.appending(path: name) }.first { FileManager.default.isExecutableFile(atPath: $0.path) } }

    /// What it said, and its code: 0 when it went well, nil when it could not start.
    func run(_ program: URL, _ words: [String], adding extra: [String: String] = [:], withErrors: Bool = true) async -> (said: [String], code: Int32?) {
        var all = Self.quiet.merging(extra) { $1 }, said: [String] = []
        all["PATH"] = ([program.deletingLastPathComponent()] + folders(for: nil)).map(\.path).joined(separator: ":") + ":/usr/bin:/bin:/usr/sbin:/sbin"
        (all["HOME"], all["PNPM_HOME"]) = (home.path, home.appending(path: "Library/pnpm").path)
        do {
            for try await line in Mole.lines(words, executable: program.path, adding: all, withErrors: withErrors) { said.append(line) }
            return (said, 0)
        } catch let failure as Mole.Failure { return (said, failure.code) } catch { return ([error.localizedDescription], nil) }
    }
    /// They look for news of themselves, or send figures, whatever they are asked.
    private static let quiet = ["HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_ANALYTICS": "1", "HOMEBREW_NO_ENV_HINTS": "1",
                                "NPM_CONFIG_UPDATE_NOTIFIER": "false", "NPM_CONFIG_AUDIT": "false", "NPM_CONFIG_FUND": "false", "NPM_CONFIG_FETCH_RETRIES": "0", "NPM_CONFIG_FETCH_TIMEOUT": "20000",
                                "DISABLE_AUTOUPDATER": "1", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1", "GIT_TERMINAL_PROMPT": "0"]
}
