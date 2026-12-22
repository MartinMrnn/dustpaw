import SwiftUI

/// Every conversation the AI tools kept on this Mac.
struct ConversationsView: View {
    @Environment(AIModel.self) private var ai

    var body: some View {
        BrowseView(listing) { entry in
            if let conversation = ai.conversations?.first(where: { $0.id == entry.id }) { ConversationDetails(conversation: conversation) }
        }
        .onAppear { ai.open(.conversations) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in ai.comeBack(to: .conversations) }
    }

    private var listing: Listing {
        let all = ai.conversations ?? [], tools = Tool.allCases.filter { tool in all.contains { $0.tool == tool } }
        return Listing(
            title: Page.conversations.rawValue, summary: all.isEmpty ? "What your AI tools kept on this Mac" : "\(count(all.count, "conversation")) in \(count(tools.count, "tool")), \(total(all.map(\.bytes)))",
            value: "Last used", sort: .value, filters: tools.count > 1 ? tools.map(\.rawValue) : [], notice: notice,
            empty: .init(icon: .messages, title: "No conversations yet", text: "The ones you have in Claude Code, Codex, Cursor or Antigravity show up here."),
            progress: ai.conversations == nil ? ("Reading your AI tools", "Nothing is changed, and nothing leaves your Mac.") : nil,
            entries: all.map { one in
                Entry(id: one.id, name: one.title, detail: one.subtitle(home: ai.home), value: one.used.map { shortDay($0) } ?? "–", order: one.used?.timeIntervalSince1970 ?? -.infinity,
                      size: Double(one.bytes), filters: [one.tool.rawValue])
            })
    }
    private var notice: Listing.Notice? {
        guard !ai.unreadable.isEmpty else { return nil }
        let tools = ai.unreadable.map(\.rawValue).formatted(.list(type: .and).locale(english))
        return .init(text: "Dustpaw can’t read the conversations of \(tools). An update may have changed their format.")
    }
}

private struct ConversationDetails: View {
    let conversation: Conversation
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
        if opener == nil { Text("\(conversation.tool.app.name) is not on this Mac, so it can’t open this.").font(Theme.caption).foregroundStyle(Theme.secondary) }
        FileButtons(url: conversation.file, openTitle: opener?.title, open: { _ in opener?.run() }, missing: { ai.reload(.conversations) })
    }
}

/// Every repo on this Mac, and what waits in it.
struct ReposView: View {
    @Environment(AIModel.self) private var ai

    var body: some View {
        BrowseView(listing) { entry in
            if let repo = ai.repos?.first(where: { $0.id == entry.id }) { RepoDetails(repo: repo) }
        }
        .onAppear { ai.open(.repos) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in ai.comeBack(to: .repos) }
    }

    private var listing: Listing {
        let all = ai.repos ?? [], sizes = all.compactMap { ai.sizes[$0.id] }
        return Listing(
            title: Page.repos.rawValue, summary: all.isEmpty ? "The folders you track with Git" : count(all.count, "repo") + (sizes.count == all.count ? ", \(total(sizes))" : ""),
            value: "Last commit", sort: .value, notice: .init(refused: ai.refused, home: ai.home),
            empty: .init(icon: .folderGit, title: "No repos yet", text: "The folders you track with Git show up here."),
            progress: ai.repos == nil ? ("Looking for repos", "This takes a few seconds. Nothing is changed.") : nil,
            entries: all.map { one in
                Entry(id: one.id, name: one.name, detail: one.subtitle(home: ai.home), value: one.commit.map { shortDay($0) } ?? "–", order: one.commit?.timeIntervalSince1970 ?? -.infinity,
                      size: ai.sizes[one.id].map(Double.init))
            })
    }
}

private struct RepoDetails: View {
    let repo: Repo
    @Environment(AIModel.self) private var ai
    @State private var pending: Repos.Pending?

    var body: some View {
        let opener = repo.opener
        Facts(repo.facts(size: ai.sizes[repo.id], pending: pending, home: ai.home))
            .task(id: repo.commit) { pending = await Repos(home: ai.home).pending(repo) }
        VStack(alignment: .leading, spacing: 7) {
            SmallTitle("Conversations")
            if repo.talks.isEmpty { Text("None").font(Theme.caption) } else { Facts(Tool.allCases.compactMap { tool in repo.talks[tool].map { (tool.rawValue, "\($0)") } }) }
        }
        FileButtons(url: repo.folder, openTitle: opener?.title, open: { _ in opener?.run() }, missing: { ai.reload(.repos) })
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
    func subtitle(home: URL) -> String { [project(home: home), tool.rawValue].compactMap { $0 }.joined(separator: " · ") }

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

extension Repo {
    private static let editors = [("VS Code", "com.microsoft.VSCode"), ("Cursor", Tool.cursor.app.id), ("Zed", "dev.zed.Zed"), ("Sublime Text", "com.sublimetext.4"), ("Terminal", "com.apple.Terminal")]

    func subtitle(home: URL) -> String { [branch ?? "No branch", place(of: folder.path, in: home.resolvingSymlinksInPath())].joined(separator: " · ") }

    /// `pending` is nil while Git is asked, and without Git.
    func facts(size: Int?, pending: Repos.Pending?, home: URL) -> [(name: String, value: String)] {
        var facts = [("Branch", branch ?? "No branch"), ("Last commit", commit.map(date) ?? "None"), ("Size", size.map { bytes(Double($0)) } ?? "…")]
        if let original { facts.append(("Copy of", original)) }
        facts.append(("Where", place(of: folder.path, in: home.resolvingSymlinksInPath())))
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
