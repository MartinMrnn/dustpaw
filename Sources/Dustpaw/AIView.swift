import SwiftUI

/// The conversations of one block.
struct ConversationsList: View {
    let block: Block
    @Environment(AIModel.self) private var ai
    @Environment(Trash.self) private var trash

    var body: some View {
        BrowseView(listing, remove: remove) { entry in
            if let conversation = ai.conversations?.first(where: { $0.id == entry.id }) { ConversationDetails(conversation: conversation) { remove(entry) }.id(entry.id) }
        }
    }

    private func remove(_ entry: Entry) {
        guard let conversation = ai.conversations?.first(where: { $0.id == entry.id }) else { return }
        if Conversations(home: ai.home).isOpen(conversation) { trash.refuse("“\(entry.name)” is open in \(conversation.tool.rawValue). Close it there first.") }
        else { trash.move(entry.name, conversation.items, risks: Removal.conversation(conversation.tool)) }
    }

    private var listing: Listing {
        let wanted = Set(block.things), all = (ai.conversations ?? []).filter { wanted.contains($0.id) }, tools = Tool.allCases.filter { tool in all.contains { $0.tool == tool } }
        return Listing(
            value: "Last used", sort: .value, filters: tools.count > 1 ? tools.map(\.rawValue) : [], things: "conversations", notice: notice,
            empty: .init(icon: .messages, title: "No conversations left"),
            entries: all.map { one in
                Entry(id: one.id, name: one.title, detail: one.subtitle(home: ai.home), value: one.used.map { shortDay($0) } ?? "–", order: one.used?.timeIntervalSince1970 ?? -.infinity,
                      size: Double(one.bytes), filters: [one.tool.rawValue], tools: [one.tool], canLeave: one.tool.ownsItsFiles)
            })
    }
    private var notice: Listing.Notice? {
        guard !ai.unreadable.isEmpty else { return nil }
        let tools = ai.unreadable.map(\.rawValue).formatted(.list(type: .and).locale(english))
        return .init(text: "Dustpaw can’t read your conversations from \(tools).")
    }
}

private struct ConversationDetails: View {
    let conversation: Conversation
    let remove: () -> Void
    @Environment(AIModel.self) private var ai
    /// Nil while the conversation is being read.
    @State private var exchange: Exchange?

    var body: some View {
        let opener = conversation.opener
        Facts(conversation.facts(exchange, home: ai.home))
            .task(id: conversation.used) {
                let conversation = conversation, reader = Conversations(home: ai.home)
                exchange = await Task.detached { reader.exchange(conversation) }.value
            }
        if let first = exchange?.first {
            VStack(alignment: .leading, spacing: 4) {
                SmallTitle("First message")
                Text(Conversation.excerpt(first)).font(Theme.caption).textSelection(.enabled)
            }
        }
        if opener == nil { Text("\(conversation.tool.app.name) isn’t installed.").font(Theme.caption).foregroundStyle(Theme.secondary) }
        if !conversation.tool.ownsItsFiles { HowToDelete(where: conversation.tool.rawValue) }
        FileButtons(url: conversation.file, openTitle: opener?.title, open: { _ in opener?.run() }, missing: { ai.forgetMissing() }, remove: conversation.tool.ownsItsFiles ? remove : nil)
    }
}

/// The projects, or the copies, of one block.
struct ReposList: View {
    let block: Block
    let state: Block.State?
    @Environment(AIModel.self) private var ai
    @Environment(Trash.self) private var trash

    var body: some View {
        BrowseView(listing, filter: state.flatMap { DevBlocks.words.names[$0] }, remove: remove) { entry in
            if let repo = ai.repos?.first(where: { $0.id == entry.id }) { RepoDetails(repo: repo, remove: entry.canLeave ? { remove(entry) } : nil).id(entry.id) }
        }
    }

    private func remove(_ entry: Entry) {
        guard let repo = ai.repos?.first(where: { $0.id == entry.id }) else { return }
        Task { await trash.ask(repo) }
    }

    private var listing: Listing {
        let wanted = Set(block.things), all = (ai.repos ?? []).filter { wanted.contains($0.id) }, states = Dictionary((ai.leftovers ?? []).map { ($0.id, $0.state) }) { first, _ in first }
        return Listing(
            value: "Last change", sort: .value, filters: block.filters, things: "projects", notice: .init(refused: ai.refused, home: ai.home),
            empty: .init(icon: .folderGit, title: "No projects left"),
            entries: all.map { one in
                Entry(id: one.id, name: one.name, detail: one.subtitle(home: ai.home), value: one.last.map { shortDay($0) } ?? "–", order: one.last?.timeIntervalSince1970 ?? -.infinity,
                      size: ai.sizes[one.id].map(Double.init), filters: states[one.id].filters, tools: one.tools, canLeave: !one.holds(ai.home.resolvingSymlinksInPath()))
            })
    }
}

/// The build files, or the temporary folders, of one block.
struct LeftoversList: View {
    let block: Block
    let state: Block.State?
    @Environment(AIModel.self) private var ai
    @Environment(Trash.self) private var trash

    var body: some View {
        BrowseView(listing, filter: state.flatMap { DevBlocks.words.names[$0] }, remove: remove) { entry in
            if let one = ai.leftovers?.first(where: { $0.id == entry.id }) {
                Facts([(one.kind == .build ? "Project" : "Conversation", one.name), ("Size", bytes(Double(one.bytes))), ("Added", date(one.added)), ("Last change", date(one.changed)), ("Where", place(of: one.path, in: ai.home.resolvingSymlinksInPath()))])
                if one.state == .inUse { Text(one.kind == .build ? "An app is working in this project." : "Something in it is still in use, or exists nowhere else.").font(Theme.caption).foregroundStyle(Theme.secondary) }
                FileButtons(url: URL(fileURLWithPath: one.path), openTitle: nil, missing: { ai.forgetMissing() }, remove: entry.canLeave ? { remove(entry) } : nil)
            }
        }
    }

    private func remove(_ entry: Entry) {
        guard let one = ai.leftovers?.first(where: { $0.id == entry.id }) else { return }
        if let dossier = Dossier([one]) { return trash.ask(dossier) }
        let removal = Removal(one.kind, isOne: true, talks: one.talks)
        trash.move(entry.name, [URL(fileURLWithPath: one.path)], risks: ["Dustpaw can’t tell whether something in it exists only here."] + removal.goes + removal.talks)
    }

    private var listing: Listing {
        let wanted = Set(block.things)
        return Listing(value: "Last change", filters: block.filters, things: "folders", empty: .init(icon: .folderOpen, title: "Nothing left here"), entries: (ai.leftovers ?? []).filter { wanted.contains($0.id) }.map { one in
            Entry(id: one.id, name: one.kind == .build ? (one.path as NSString).lastPathComponent : one.name, detail: one.kind == .build ? one.name : place(of: one.path, in: ai.home.resolvingSymlinksInPath()), value: shortDay(one.changed), order: one.changed.timeIntervalSince1970,
                  size: Double(one.bytes), filters: Optional(one.state).filters, canLeave: one.state != .inUse)
        })
    }
}

extension Block {
    /// The filters of its list, when there is something to choose.
    var filters: [String] { let all = State.allCases.filter { counts[$0] != nil }.compactMap { DevBlocks.words.names[$0] }; return all.count > 1 ? all : [] }
}
extension Block.State? {
    var filters: Set<String> { flatMap { DevBlocks.words.names[$0] }.map { [$0] } ?? [] }
}

private struct RepoDetails: View {
    let repo: Repo
    let remove: (() -> Void)?
    @Environment(AIModel.self) private var ai
    @State private var pending: Repos.Pending?
    @State private var libraries: Repos.Libraries?

    var body: some View {
        let opener = repo.opener
        if !repo.hasGit { Caution(title: "May be the only copy", text: "This project is in a hidden folder and has no Git history.") }
        Facts(repo.facts(size: ai.sizes[repo.id], libraries: libraries, pending: pending, home: ai.home))
            .task(id: repo.commit) { pending = repo.hasGit ? await Repos(home: ai.home).pending(repo) : nil }
            .task(id: repo.id) { let repo = repo, reader = Repos(home: ai.home); libraries = await Task.detached { reader.libraries(of: repo) }.value }
        VStack(alignment: .leading, spacing: 7) {
            SmallTitle("Conversations")
            if repo.talks.isEmpty { Text("None").font(Theme.caption) } else {
                // The last one can be the only reason why a copy is still in use.
                Facts(repo.talked(last: Talks(ai.conversations ?? []).inside(repo.folder.path).compactMap(\.used).max()))
            }
        }
        FileButtons(url: repo.folder, openTitle: opener?.title, open: { _ in opener?.run() }, missing: { ai.forgetMissing() }, remove: remove)
    }
}

private struct SmallTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary).accessibilityAddTraits(.isHeader) }
}

// MARK: words

/// What the "Open" button says and does.
struct Opener {
    let title: String
    let run: @MainActor () -> Void

    @MainActor static func app(_ id: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
}

extension Conversation {
    func subtitle(home: URL) -> String { project(home: home) ?? "No project" }

    /// `exchange` is nil while the conversation is being read.
    func facts(_ exchange: Exchange?, home: URL) -> [(name: String, value: String)] {
        var facts = [("Project", project(home: home) ?? "None"), ("Tool", tool.rawValue), ("Started", started.map(date) ?? "Unknown"), ("Last used", used.map(date) ?? "Unknown")]
        if exchange == nil { facts.append(("Messages", "…")) } else if let messages = exchange?.messages { facts.append(("Messages", messages.formatted(.number.locale(english)))) }
        return facts + [("Size", Dustpaw.bytes(Double(bytes)))]
    }
    /// Enough to recognise it, without scrolling.
    static func excerpt(_ text: String) -> String { text.count > 300 ? text.prefix(300).trimmingCharacters(in: .whitespacesAndNewlines) + "…" : text }

    /// Nil when its app is not on this Mac.
    @MainActor var opener: Opener? {
        guard let app = Opener.app(tool.app.id) else { return nil }
        guard let link = tool.link(key) else { return Opener(title: "Open \(tool.app.name)") { NSWorkspace.shared.openApplication(at: app, configuration: .init()) } }
        return Opener(title: "Open in \(tool.app.name)") { NSWorkspace.shared.open([link], withApplicationAt: app, configuration: .init()) }
    }
}

extension Repos.Risk {
    var words: String {
        switch self {
        case .unknown: "Dustpaw can’t tell whether all its work is saved somewhere else."
        case .changes: "Some changes are not committed: they exist only in this folder."
        case .commits: "Some commits are not pushed: that work exists only in this folder."
        case .loose: "Some commits are on no branch: they are lost without this copy."
        case .copies(let names): names.count == 1 ? "Its other working copy, \(names[0]), stops working without it." : "Its \(names.count) other working copies stop working without it."
        case .history: "It has no Git history: this may be the only copy."
        case .inUse: "Its conversation in Claude still works in this folder."
        case .drafts(let n): "It holds \(n == 1 ? "a project" : "\(n) projects"), with work that exists nowhere else."
        }
    }
}

extension Repo {
    private static let editors = [("VS Code", "com.microsoft.VSCode"), (Tool.cursor.app.name, Tool.cursor.app.id), ("Zed", "dev.zed.Zed"), ("Sublime Text", "com.sublimetext.4"), ("Terminal", "com.apple.Terminal")]

    func subtitle(home: URL) -> String {
        let state = hasGit ? branch ?? "No branch" : "no Git"
        // Its logo says which one.
        return (maker != nil ? ["Made by AI", state] : [state, place(of: folder.path, in: home.resolvingSymlinksInPath())]).joined(separator: " · ")
    }

    func talked(last: Date?) -> [(name: String, value: String)] {
        var facts: [(name: String, value: String)] = Tool.allCases.compactMap { tool in talks[tool].map { (tool.rawValue, "\($0)") } }
        if let last { facts.append(("Last one", date(last))) }
        return facts
    }
    /// `pending` is nil while Git is asked, and without Git.
    func facts(size: Int?, libraries: Repos.Libraries? = nil, pending: Repos.Pending?, home: URL) -> [(name: String, value: String)] {
        var facts = maker.map { [("Made by", $0.rawValue)] } ?? []
        facts += hasGit ? [("Branch", branch ?? "No branch"), ("Last commit", commit.map(date) ?? "None")] : [("Last change", changed.map(date) ?? "Unknown")]
        if let signed {
            let all = signed.all < 1000 ? "\(signed.all)" : "the last 1,000"
            facts.append(("AI commits", "\(signed.count) of \(all), with \(signed.names.formatted(.list(type: .and).locale(english)))"))
        }
        if !guides.isEmpty { facts.append(("AI files", guides.joined(separator: "\n"))) }
        facts.append(("Size", size.map { bytes(Double($0)) } ?? "…"))
        if let libraries { facts.append(("Libraries", bytes(Double(libraries.bytes)) + (libraries.back.map { ", \($0.map { "“\($0)”" }.joined(separator: " and ")) \($0.count == 1 ? "brings" : "bring") them back" } ?? ""))) }
        if let original { facts.append(("Copy of", original)) }
        // The Claude app puts its folders in two others, named with identifiers.
        let folders = place(of: folder.path, in: home.resolvingSymlinksInPath()).components(separatedBy: " › ").filter { UUID(uuidString: $0) == nil }
        facts.append(("Where", folders.joined(separator: " › ")))
        guard hasGit else { return facts }
        switch pending {
        case nil: if Repos.git != nil { facts += [("Changes", "…"), ("To push", "…")] }
        case .unknown: facts += [("Changes", "Unknown"), ("To push", "Unknown")]
        case .known(let changes, let toPush):
            facts.append(("Changes", changes == 0 ? "None" : changes.formatted(.number.locale(english))))
            facts.append(("To push", toPush.map { $0 == 0 ? "Nothing" : count($0, "commit") } ?? "No remote branch"))
        }
        return facts
    }

    @MainActor var opener: Opener? {
        let found = Self.editors.lazy.compactMap { name, id in Opener.app(id).map { (name, $0) } }.first
        return found.map { name, app in Opener(title: "Open in \(name)") { NSWorkspace.shared.open([folder], withApplicationAt: app, configuration: .init()) } }
    }
}
