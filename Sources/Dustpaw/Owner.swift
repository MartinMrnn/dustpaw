import Foundation

/// Who put a thing on this Mac. Never a guess: without a proof, nobody.
enum Owner: Hashable, Sendable {
    case tool(Tool), you, unknown
    var name: String { switch self { case .tool(let tool): tool.rawValue; case .you: "You"; case .unknown: "No trace of an AI" } }

    /// Each AI tool has folders of its own.
    private static let folders: [(name: String, tool: Tool)] = [
        ("/.claude/", .claude), ("/.local/share/claude/", .claude), ("/Library/Application Support/Claude/", .claude), ("/.codex/", .codex),
        ("/.cursor/", .cursor), ("/Library/Application Support/Cursor/", .cursor), ("/.gemini/", .antigravity), ("/Library/Application Support/Antigravity/", .antigravity),
    ]
    static func tool(of path: String) -> Tool? {
        path.contains(/^(?:\/private)?\/tmp\/claude-\d+\//) ? .claude : folders.first { (path + "/").contains($0.name) }?.tool
    }

    /// Its folder, then the command that made it, then who signed its commits. The commits of a copy are those of its project.
    init(_ repo: Repo, _ traces: Traces) {
        let path = repo.folder.path
        if let tool = repo.maker ?? Self.tool(of: path) ?? (traces.folders.contains(path) ? .claude : nil) ?? (repo.original == nil ? repo.signed?.names.lazy.compactMap(Tool.init).first : nil) { self = .tool(tool) }
        else { self = repo.isYours ? .you : .unknown }
    }
    init(_ program: Program, _ traces: Traces) {
        if let tool = Self.tool(of: program.file.resolvingSymlinksInPath().path) { self = .tool(tool); return }
        // For a language: "3.13", or "3.13.12".
        var names = [program.name]
        if let language = program.language, let version = program.version { names += [language.series(version), version] }
        let asked = program.installer.map { by in names.flatMap { traces.tools["\(by.rawValue) \($0)"] ?? [] } } ?? []
        // Asking Homebrew for what is already there changes nothing: only the day it arrived counts. The others install it again.
        let arrived = program.installer == .homebrew ? (try? program.file.resourceValues(forKeys: [.creationDateKey]))?.creationDate : program.installed
        let isItsWork = asked.contains { day in arrived.map { day <= $0 + 60 && (program.installer != .homebrew || day > $0 - 86_400) } ?? false }
        self = isItsWork ? .tool(.claude) : .unknown
    }
    init(_ gear: Gear) { self = (Self.tool(of: gear.file.path) ?? gear.tools.first).map(Owner.tool) ?? .unknown }
}

/// What Claude Code installed, copied or cloned, from the commands in its conversations. Names, folders and dates: no sentence is kept.
struct Traces: Equatable, Sendable {
    /// "Homebrew ripgrep", and each time it was asked for.
    var tools: [String: [Date]] = [:]
    /// Clones and working copies.
    var folders: Set<String> = []

    private static let ways: [(words: [String], isGlobal: Bool, installer: Program.Installer)] = [
        (["brew", "install"], false, .homebrew), (["npm", "install"], true, .npm), (["npm", "i"], true, .npm), (["npm", "add"], true, .npm), (["pnpm", "add"], true, .pnpm), (["pnpm", "install"], true, .pnpm),
        (["bun", "add"], true, .bun), (["bun", "install"], true, .bun), (["uv", "tool", "install"], false, .uv), (["uv", "python", "install"], false, .uv), (["pipx", "install"], false, .pipx), (["cargo", "install"], false, .rust), (["go", "install"], false, .go),
    ]
    /// What a line must hold to be worth reading.
    static let hints = [" install", " i -g", " add ", "git clone"]

    /// One command, that may be several in a row.
    mutating func read(_ command: String, in folder: String?, on date: Date) {
        var here = folder
        func path(_ word: String) -> String? {
            if word.hasPrefix("/") { return URL(fileURLWithPath: word).standardizedFileURL.path }
            guard let here, !word.contains("$"), !word.hasPrefix("~") else { return nil }
            return URL(fileURLWithPath: here).appending(path: word).standardizedFileURL.path
        }
        for part in command.split(separator: /\n|&&|\|\||[;|]/) {
            var words = part.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"'()")) }
            while let first = words.first, first == "sudo" || first.contains(/^[A-Z_]+=/) { words.removeFirst() }
            guard let program = words.first else { continue }
            if program == "cd" { here = words.count > 1 ? path(words[1]) : nil; continue }
            if program == "git" {
                var at = here
                if words.count > 2, words[1] == "-C" { at = path(words[2]); words.removeSubrange(1...2) }
                let rest = Array(words.dropFirst())
                if rest.first == "clone" {
                    let names = Self.names(rest.dropFirst(), taking: ["-b", "--branch", "--depth", "-o", "--origin", "-c", "--filter"])
                    guard let source = names.first else { continue }
                    let name = String((source.split(whereSeparator: { "/:".contains($0) }).last ?? "").replacing(/\.git$/, with: ""))
                    if let made = path(names.count > 1 ? names[1] : name) { folders.insert(made) }
                } else if rest.starts(with: ["worktree", "add"]), let name = Self.names(rest.dropFirst(2), taking: ["-b", "-B", "--reason"]).first {
                    let before = here; here = at
                    if let made = path(name) { folders.insert(made) }
                    here = before
                }
            } else if let way = Self.ways.first(where: { words.starts(with: $0.words) }), !way.isGlobal || words.contains("-g") || words.contains("--global") {
                for name in Self.names(words.dropFirst(way.words.count), taking: ["--prefix", "--python", "--with", "--version", "--features", "--git"]) {
                    guard let name = Self.plain(name, way.installer) else { continue }
                    tools["\(way.installer.rawValue) \(name)", default: []].append(date)
                }
            }
        }
    }
    /// The words that are not options, nor their values.
    private static func names(_ words: some Sequence<String>, taking options: Set<String>) -> [String] {
        var names: [String] = [], isValue = false
        for word in words {
            if isValue { isValue = false } else if word.hasPrefix("-") { isValue = options.contains(word) } else if word.contains(/^\d*[<>&#]/) { break } else { names.append(word) }
        }
        return names
    }
    /// The name its installer knows it by, without its version or where it comes from.
    private static func plain(_ word: String, _ installer: Program.Installer) -> String? {
        let name: Substring = switch installer {
        // "python@3.12" is a name of its own.
        case .homebrew: word.split(separator: "/").last ?? ""
        case .npm, .pnpm, .bun: word.dropFirst().lastIndex(of: "@").map { word[..<$0] } ?? word[...]
        case .go: (word.split(separator: "@").first ?? "").split(separator: "/").last ?? ""
        case .rust: word.split(separator: "@").first ?? ""
        default: word.prefix { !"[=<>~!@".contains($0) }
        }
        return name.isEmpty ? nil : String(name)
    }
}
