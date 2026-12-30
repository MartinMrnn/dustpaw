import AppKit
import SQLite3

/// The AI tools Dustpaw can read.
enum Tool: String, CaseIterable {
    case claude = "Claude Code", codex = "Codex", cursor = "Grok Build", antigravity = "Antigravity"

    /// The app that shows its conversations. Found by identifier, never by link: any app can claim a link.
    var app: (name: String, id: String) {
        switch self {
        case .claude: ("Claude", "com.anthropic.claudefordesktop")
        case .codex: ("ChatGPT", "com.openai.codex")
        case .cursor: ("Grok Build", "com.todesktop.230313mzl4w4u92")
        case .antigravity: ("Antigravity", "com.google.antigravity")
        }
    }
    /// A file for each conversation, that the tool can do without. The others have an index or a database that would still name it.
    var ownsItsFiles: Bool { self == .claude || self == .codex }
    /// The link to one conversation, for the tools that have one.
    func link(_ key: String) -> URL? {
        guard UUID(uuidString: key) != nil else { return nil }
        switch self {
        case .claude: return URL(string: "claude://resume?session=\(key)")
        case .codex: return URL(string: "codex://threads/\(key)")
        case .cursor, .antigravity: return nil
        }
    }
}

/// One conversation, as its tool keeps it.
struct Conversation: Identifiable, Sendable {
    let tool: Tool
    /// The tool's own identifier.
    let key: String
    let title: String
    /// Where it last worked.
    let folder: String?
    let started: Date?
    let used: Date?
    let bytes: Int
    /// What "Show in Finder" shows.
    let file: URL

    /// A tool can keep the same conversation in two folders.
    var id: String { "\(file.path) \(key)" }

    /// What goes to the Trash. Claude Code keeps the subagents and the images in a folder of the same name.
    var items: [URL] {
        let folder = file.deletingPathExtension()
        return tool == .claude && FileManager.default.fileExists(atPath: folder.path) ? [file, folder] : [file]
    }

    /// Read from the path alone: looking at the disk could make macOS ask for access.
    func project(home: URL) -> String? {
        guard var path = folder, !path.isEmpty else { return nil }
        if let worktree = path.range(of: "/.claude/worktrees/") { path = String(path[..<worktree.lowerBound]) }
        guard path != home.path, path != "/", !path.contains("/Claude/scratch-workspaces/") else { return nil }
        return URL(fileURLWithPath: path).lastPathComponent
    }
}

/// Where conversations took place, from the paths alone: looking at the disk could make macOS ask for access.
/// shortcut: a folder that a tool knows through a link is missed; follow the links if someone works that way
struct Talks: Sendable {
    struct One: Sendable { let tool: Tool, folder: String, used: Date? }
    private let all: [One]
    init(_ conversations: [Conversation]) { all = conversations.compactMap { one in one.folder.map { One(tool: one.tool, folder: plain($0), used: one.used) } } }

    /// In a folder or below it.
    func inside(_ folder: String) -> [One] {
        let folder = plain(folder)
        return all.filter { $0.folder == folder || $0.folder.hasPrefix(folder + "/") }
    }
    static func count(_ ones: [One]) -> [Tool: Int] { ones.reduce(into: [:]) { $0[$1.tool, default: 0] += 1 } }
}

/// What takes reading a whole conversation.
struct Exchange: Equatable, Sendable {
    var first: String?
    /// What was typed, and the answers that have text. Nil when none was understood: zero would be a lie.
    var messages: Int?
}

/// Reads what the AI tools left in the home folder. Nothing is written, nothing is kept on disk.
struct Conversations: Sendable {
    struct Unreadable: Error {}
    var home = FileManager.default.homeDirectoryForCurrentUser

    /// Newest first, with the tools whose format was not understood.
    func all() -> (found: [Conversation], unreadable: [Tool]) {
        var found: [Conversation] = [], unreadable: [Tool] = []
        for tool in Tool.allCases {
            do { found += try read(tool) } catch { unreadable.append(tool) }
        }
        return (found.sorted { ($0.used ?? .distantPast) > ($1.used ?? .distantPast) }, unreadable)
    }

    private func read(_ tool: Tool) throws -> [Conversation] {
        switch tool {
        case .claude: claude()
        case .codex: try codex()
        case .cursor: try cursor()
        case .antigravity: try antigravity()
        }
    }

    func exchange(_ conversation: Conversation) -> Exchange {
        switch conversation.tool {
        case .claude: claudeExchange(conversation.file)
        case .codex: codexExchange(conversation)
        case .cursor: (try? cursorExchange(conversation.key)) ?? Exchange()
        case .antigravity: antigravityExchange(conversation.key)
        }
    }

    // MARK: Claude Code, one file of JSON lines per conversation

    private func claude() -> [Conversation] {
        let root = home.appending(path: ".claude/projects")
        return children(root).flatMap(children).filter { $0.pathExtension == "jsonl" }.map { file in
            var title: String?, folder: String?, used: Date?
            // The title and the folder are written again as the conversation goes on: the last ones are near the end.
            var window = 65_536
            while true {
                let (end, isWhole) = slice(file, last: window)
                for line in objects(end) {
                    if line["type"] as? String == "custom-title" { title = line["customTitle"] as? String ?? title }
                    folder = line["relocatedCwd"] as? String ?? line["cwd"] as? String ?? folder
                    used = date(line["timestamp"]) ?? used
                }
                if isWhole || (folder != nil && used != nil) { break }
                window *= 4
            }
            let key = file.deletingPathExtension().lastPathComponent
            return Conversation(
                tool: .claude, key: key, title: Self.title(title, or: { claudeFirst(file) }), folder: folder,
                started: objects(slice(file, first: 65_536)).lazy.compactMap { date($0["timestamp"]) }.first, used: used ?? modified(file),
                // Its subagents and its images are in a folder of the same name.
                bytes: HomeScan.weight(of: file) + HomeScan.weight(of: file.deletingPathExtension()), file: file)
        }
    }

    /// Claude Code would write the rest of it in a new file. It notes each session that runs.
    func isOpen(_ conversation: Conversation) -> Bool { conversation.tool == .claude && running()?.contains(conversation.key) == true }
    /// Nil without its notes about them.
    func running() -> Set<String>? {
        let folder = home.appending(path: ".claude/sessions")
        guard folder.isThere else { return nil }
        return Set(children(folder).compactMap { file in
            guard let data = try? Data(contentsOf: file), let session = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let process = session["pid"] as? Int32 else { return nil }
            return kill(process, 0) == 0 ? session["sessionId"] as? String : nil
        })
    }

    /// The temporary folders Claude Code names by a number, each with the conversations that call it theirs. Only its own note counts: anyone can write such a path in a message.
    func rooms() -> [String: Set<String>] {
        var rooms: [String: Set<String>] = [:]
        for file in children(home.appending(path: ".claude/projects")).flatMap(children) where file.pathExtension == "jsonl" {
            eachLine(file, containing: "\"environment\"", and: ["Scratchpad directory"]) { line in
                guard line["type"] as? String == "attachment", (line["attachment"] as? [String: Any])?["type"] as? String == "environment",
                      let room = (line["rendered"] as? [[String: Any]] ?? []).lazy.compactMap({ ($0["content"] as? String)?.firstMatch(of: /Scratchpad directory: (\/\S+)\/scratchpad\b/)?.1 }).first else { return true }
                rooms[plain(String(room)), default: []].insert(file.deletingPathExtension().lastPathComponent)
                return false
            }
        }
        return rooms
    }

    /// What it installed, copied or cloned. Its subagents write in files of their own.
    func traces() -> Traces {
        var traces = Traces()
        for file in children(home.appending(path: ".claude/projects")).flatMap(children).flatMap({ $0.pathExtension == "jsonl" ? [$0] : children($0.appending(path: "subagents")) }) {
            eachLine(file, containing: "\"tool_use\"", and: Traces.hints) { line in
                guard let date = date(line["timestamp"]) else { return true }
                for part in (line["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] where part["name"] as? String == "Bash" {
                    if let command = (part["input"] as? [String: Any])?["command"] as? String { traces.read(command, in: line["cwd"] as? String, on: date) }
                }
                return true
            }
        }
        return traces
    }

    private func claudeFirst(_ file: URL) -> String? {
        var first: String?
        eachLine(file, containing: "\"user\"") { line in first = Self.typed(line); return first == nil }
        return first
    }

    private func claudeExchange(_ file: URL) -> Exchange {
        var first: String?, typed = 0, answers = Set<String>()
        eachLine(file, containing: "\"type\"") { line in
            if let text = Self.typed(line) { typed += 1; first = first ?? text }
            if line["type"] as? String == "assistant", line["isSidechain"] as? Bool != true, let message = line["message"] as? [String: Any],
               let id = message["id"] as? String, Self.text(message["content"]) != nil { answers.insert(id) }
            return true
        }
        return Exchange(first: first, messages: typed + answers.count == 0 ? nil : typed + answers.count)
    }

    /// What someone typed, without what Claude Code adds around it. Nil for tool results, summaries and notes.
    private static func typed(_ line: [String: Any]) -> String? {
        guard line["type"] as? String == "user", line["toolUseResult"] == nil,
              !["isMeta", "isSidechain", "isCompactSummary"].contains(where: { line[$0] as? Bool == true }),
              let raw = text((line["message"] as? [String: Any])?["content"]) else { return nil }
        if let command = raw.firstMatch(of: /<command-name>(.*?)<\/command-name>/) {
            let arguments = raw.firstMatch(of: /(?s)<command-args>(.*?)<\/command-args>/)?.1 ?? ""
            return "\(command.1) \(arguments)".trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let words = raw.replacing(/(?s)<system-reminder>.*?<\/system-reminder>/, with: "").replacing(/<\/?pasted_content[^>]*>/, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }

    private static func text(_ content: Any?) -> String? {
        let text = content as? String ?? (content as? [[String: Any]])?.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: "\n")
        return text?.isEmpty == false ? text : nil
    }

    // MARK: Codex, an index of its conversations and one file for each

    private func codex() throws -> [Conversation] {
        let version = { (file: URL) in Int(file.deletingPathExtension().lastPathComponent.dropFirst("state_".count)) ?? 0 }
        guard let file = children(home.appending(path: ".codex")).filter({ $0.lastPathComponent.hasPrefix("state_") && $0.pathExtension == "sqlite" })
            .max(by: { version($0) < version($1) }) else { return [] }
        return try Database(file).rows("select id, title, first_user_message, cwd, created_at, updated_at, rollout_path from threads where coalesce(agent_role, '') = ''").compactMap { row in
            // Codex packs the old ones, and leaves out those whose file is gone.
            guard let path = row[6], let rollout = [path, path + ".zst"].map(URL.init(fileURLWithPath:)).first(where: exists) else { return nil }
            return Conversation(tool: .codex, key: row[0] ?? "", title: Self.title(row[1], or: { row[2] }), folder: row[3],
                                started: seconds(row[4]), used: seconds(row[5]), bytes: HomeScan.weight(of: rollout), file: rollout)
        }
    }

    private func codexExchange(_ conversation: Conversation) -> Exchange {
        var exchange = Exchange()
        eachLine(conversation.file, containing: #"_message""#) { line in
            guard line["type"] as? String == "event_msg", let payload = line["payload"] as? [String: Any], let text = payload["message"] as? String else { return true }
            let type = payload["type"] as? String
            guard type == "user_message" || type == "agent_message" else { return true }
            exchange.messages = (exchange.messages ?? 0) + 1
            if type == "user_message", exchange.first == nil { exchange.first = text }
            return true
        }
        return exchange
    }

    // MARK: Grok Build, everything in one database. It was called Cursor, and its folders still are

    var cursorFile: URL { home.appending(path: "Library/Application Support/Cursor/User/globalStorage/state.vscdb") }

    private func cursor() throws -> [Conversation] {
        guard exists(cursorFile) else { return [] }
        let transcripts = Dictionary(children(home.appending(path: ".cursor/projects")).flatMap { children($0.appending(path: "agent-transcripts")) }
            .map { ($0.lastPathComponent, $0.appending(path: $0.lastPathComponent + ".jsonl")) }, uniquingKeysWith: { first, _ in first })
        // Without a message, it is a draft nobody sent.
        return try Database(cursorFile).rows("""
            select composerId, json_extract(value, '$.name'), json_extract(value, '$.workspaceIdentifier.uri.fsPath'), createdAt, lastUpdatedAt,
                (select sum(length(cast(value as blob))) from cursorDiskKV where key >= 'bubbleId:' || composerId || ':' and key < 'bubbleId:' || composerId || ';') as size
            from composerHeaders where isSubagent = 0 and size > 0
            """).map { row in
            let key = row[0] ?? "", transcript = transcripts[key].flatMap { exists($0) ? $0 : nil }
            return Conversation(tool: .cursor, key: key, title: Self.title(row[1], or: { (try? cursorExchange(key))?.first }), folder: row[2],
                                started: seconds(row[3], per: 1000), used: seconds(row[4] ?? row[3], per: 1000),
                                bytes: (row[5].flatMap { Int($0) } ?? 0) + (transcript.map { HomeScan.weight(of: $0.deletingLastPathComponent()) } ?? 0), file: transcript ?? cursorFile)
        }
    }

    private func cursorExchange(_ key: String) throws -> Exchange {
        // 1 is what was typed, 2 an answer. The few without a date come from before the others.
        let rows = try Database(cursorFile).rows("""
            select json_extract(value, '$.type'), json_extract(value, '$.text') from cursorDiskKV
            where key >= 'bubbleId:' || ?1 || ':' and key < 'bubbleId:' || ?1 || ';' and json_extract(value, '$.text') <> '' order by json_extract(value, '$.createdAt')
            """, key)
        return Exchange(first: rows.first { $0[0] == "1" }?[1], messages: rows.count)
    }

    // MARK: Antigravity, an index and a folder for each conversation

    private var antigravityFolder: URL { home.appending(path: ".gemini/antigravity") }
    private func transcript(_ key: String) -> URL { antigravityFolder.appending(path: "brain/\(key)/.system_generated/logs/transcript.jsonl") }

    private func antigravity() throws -> [Conversation] {
        let index = antigravityFolder.appending(path: "conversation_summaries.db")
        guard exists(index) else { return [] }
        return try Database(index).rows("select conversation_id, title, preview, workspace_uris, last_modified_time from conversation_summaries where coalesce(parent_conversation_id, '') = ''").map { row in
            let key = row[0] ?? "", file = antigravityFolder.appending(path: "conversations/\(key).db")
            let folder = row[3].flatMap { $0.firstMatch(of: /file:\/\/[^",\]\s]+/) }.flatMap { URL(string: String($0.0)) }?.path
            return Conversation(tool: .antigravity, key: key, title: Self.title(row[1], or: { row[2] }), folder: folder,
                                started: objects(slice(transcript(key), first: 65_536)).first.flatMap { date($0["created_at"]) }, used: date(row[4]),
                                bytes: HomeScan.weight(of: file) + HomeScan.weight(of: antigravityFolder.appending(path: "brain/\(key)")), file: exists(file) ? file : index)
        }
    }

    private func antigravityExchange(_ key: String) -> Exchange {
        var exchange = Exchange()
        eachLine(transcript(key), containing: "\"type\"") { line in
            guard let text = line["content"] as? String, !text.isEmpty else { return true }
            let type = line["type"] as? String
            guard type == "USER_INPUT" || type == "PLANNER_RESPONSE" else { return true }
            exchange.messages = (exchange.messages ?? 0) + 1
            if type == "USER_INPUT", exchange.first == nil {
                exchange.first = (text.firstMatch(of: /(?s)<USER_REQUEST>(.*?)<\/USER_REQUEST>/).map { String($0.1) } ?? text).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return true
        }
        return exchange
    }

    // MARK: helpers

    static func title(_ given: String?, or first: () -> String?) -> String {
        for text in [given, given?.isEmpty == false ? nil : first()] {
            if let line = text?.split(whereSeparator: \.isNewline).lazy.map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: { !$0.isEmpty }) { return String(line.prefix(120)) }
        }
        return "Untitled conversation"
    }

    private func exists(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: file.path) }
    private func children(_ folder: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] }
    private func modified(_ file: URL) -> Date? { try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }

    private func slice(_ file: URL, first count: Int) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return Data() }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: count)) ?? Data()
    }
    private func slice(_ file: URL, last count: Int) -> (end: Data, isWhole: Bool) {
        guard let handle = try? FileHandle(forReadingFrom: file), let size = try? handle.seekToEnd() else { return (Data(), true) }
        defer { try? handle.close() }
        let start = size > count ? size - UInt64(count) : 0
        try? handle.seek(toOffset: start)
        return ((try? handle.readToEnd()) ?? Data(), start == 0)
    }
    /// The lines that are whole: a slice cuts its first and last ones.
    private func objects(_ data: Data) -> [[String: Any]] {
        data.split(separator: 10).compactMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
    /// Line by line, since a conversation can weigh over 100 MB. `body` returns false to stop.
    private func eachLine(_ file: URL, containing word: String, and others: [String] = [], _ body: ([String: Any]) -> Bool) {
        guard let stream = fopen(file.path, "r") else { return }
        var line: UnsafeMutablePointer<CChar>?, room = 0
        defer { free(line); fclose(stream) }
        while case let count = getline(&line, &room, stream), count > 0, let line {
            func holds(_ word: String) -> Bool { memmem(line, count, word, word.utf8.count) != nil }
            guard holds(word), others.isEmpty || others.contains(where: holds) else { continue }
            let goesOn = autoreleasepool {
                guard let object = try? JSONSerialization.jsonObject(with: Data(bytesNoCopy: line, count: count, deallocator: .none)) as? [String: Any] else { return true }
                return body(object)
            }
            if !goesOn { return }
        }
    }
    /// "2026-12-22T19:27:04.123Z" or "2026-12-22 19:27:04.123456+00:00": what follows the seconds does not matter here.
    private func date(_ text: Any?) -> Date? {
        guard let text = text as? String, text.count >= 19 else { return nil }
        let zone = text.firstMatch(of: /[+-]\d\d:\d\d$/).map { String($0.0) } ?? "Z"
        return try? Date(text.prefix(19).replacing(" ", with: "T") + zone, strategy: .iso8601)
    }
    private func seconds(_ text: String?, per second: Double = 1) -> Date? { text.flatMap(Double.init).map { Date(timeIntervalSince1970: $0 / second) } }
}

/// Another app's database, opened so that nothing changes in it or next to it.
final class Database {
    private var handle: OpaquePointer?

    init(_ file: URL) throws {
        // Once its app is closed, such a database only opens as immutable. With a -wal file it must not: the last changes are in there.
        let closed = !FileManager.default.fileExists(atPath: file.path + "-wal")
        let path = file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.path
        guard sqlite3_open_v2("file:\(path)?mode=ro\(closed ? "&immutable=1" : "")", &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            sqlite3_close(handle)
            throw Conversations.Unreadable()
        }
        sqlite3_busy_timeout(handle, 1000)
    }
    deinit { sqlite3_close(handle) }

    func rows(_ query: String, _ argument: String? = nil) throws -> [[String?]] {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(handle, query, -1, &statement, nil) == SQLITE_OK else { throw Conversations.Unreadable() }
        // SQLite copies the text (-1) before the call ends.
        if let argument { sqlite3_bind_text(statement, 1, argument, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        var rows: [[String?]] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append((0..<sqlite3_column_count(statement)).map { column in sqlite3_column_text(statement, column).map { String(cString: $0) } })
            case SQLITE_DONE: return rows
            default: throw Conversations.Unreadable()
            }
        }
    }
}
