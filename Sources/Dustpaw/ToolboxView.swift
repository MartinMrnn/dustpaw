import SwiftUI

/// What was made for the AI tools, and which of them use it.
struct ToolboxView: View {
    @Environment(AIModel.self) private var ai
    @Environment(Trash.self) private var trash

    var body: some View {
        BrowseView(listing, remove: remove) { entry in
            if let gear = ai.gear?.first(where: { $0.id == entry.id }) { GearDetails(gear: gear, all: ai.gear ?? [], remove: entry.canLeave ? { remove(entry) } : nil) }
        }
        .onAppear { ai.open(.toolbox) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in ai.comeBack(to: .toolbox) }
    }

    private func remove(_ entry: Entry) {
        guard let gear = ai.gear?.first(where: { $0.id == entry.id }) else { return }
        trash.move(gear.name, gear.items)
    }

    private var listing: Listing {
        let all = ai.gear ?? []
        let kinds = [Gear.Kind.skill, .plugin, .connector, .agent, .instructions].compactMap { kind in
            let n = all.filter { $0.kind == kind }.count
            return n == 0 ? nil : count(n, kind == .instructions ? "instruction" : kind.rawValue.lowercased())
        }
        return Listing(
            title: Page.toolbox.rawValue, summary: all.isEmpty ? "What your AI tools know how to do" : kinds.joined(separator: ", "),
            value: "Last used", sort: .value, filters: ["Skills", "Connectors", "Agents", "Instructions"], things: "", notice: notice,
            empty: .init(icon: .briefcase, title: "Nothing here yet", text: "Works with Claude Code, Codex, Grok Build and Antigravity."),
            progress: ai.gear == nil ? ("Looking for skills and connectors", "") : nil,
            entries: all.map { one in
                Entry(id: one.id, name: one.name, detail: [one.project, one.kind.rawValue].compactMap { $0 }.joined(separator: " · "), value: one.used.map { shortDay($0) } ?? "–", order: one.used?.timeIntervalSince1970 ?? -.infinity,
                      size: one.bytes.map(Double.init), filters: [one.kind.filter], tools: one.tools, isFlagged: one.signal(among: all) != nil, canLeave: !one.items.isEmpty)
            })
    }
    private var notice: Listing.Notice? {
        if let refused = Listing.Notice(refused: ai.refused, home: ai.home) { return refused }
        return ai.unclear.isEmpty ? nil : .init(text: "Dustpaw can’t read \(ai.unclear.map { trail($0, in: ai.home) }.formatted(.list(type: .and).locale(english))).")
    }
}

private struct GearDetails: View {
    let gear: Gear
    let all: [Gear]
    let remove: (() -> Void)?
    @Environment(AIModel.self) private var ai

    var body: some View {
        if let about = gear.about, !about.isEmpty { Text(Conversation.excerpt(about)).font(Theme.caption).foregroundStyle(Theme.secondary).textSelection(.enabled) }
        if let words = gear.signal(among: all)?.words(for: gear, among: all, home: ai.home) {
            VStack(alignment: .leading, spacing: 2) { Text(words.title).font(.system(size: 12, weight: .semibold)); Text(words.text).font(Theme.caption) }
                .foregroundStyle(Mood.Level.warning.ink).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(Mood.Level.warning.fill.opacity(0.12), in: .rect(cornerRadius: 8))
                .accessibilityElement(children: .combine)
        }
        Facts(gear.facts(home: ai.home))
        if gear.kind == .plugin { HowToDelete(where: "/plugin in Claude Code") }
        if gear.kind == .connector { HowToDelete(where: "the settings of \(gear.readers.map(\.name).formatted(.list(type: .or).locale(english)))") }
        // Settings hold keys: they are shown in the Finder, never opened from here.
        FileButtons(url: gear.file, openTitle: remove == nil || gear.isGone ? nil : "Open", open: { _ in NSWorkspace.shared.open(gear.text) }, missing: { ai.reload(.toolbox) }, remove: remove)
    }
}

/// Who uses a line, put down a little tilted. Same shadows as the sheets of Clean.
struct ToolLogos: View {
    let tools: [Tool]
    var body: some View {
        HStack(spacing: -12) {
            ForEach(tools, id: \.self) { tool in
                Group {
                    if let logo = Logo.of([tool.app.id]) { Image(nsImage: logo).resizable().interpolation(.high) }
                    else { IconView(.terminal).foregroundStyle(Theme.secondary).frame(width: 26, height: 26).background(.white, in: .rect(cornerRadius: 6)) }
                }
                .frame(width: 32, height: 32)
                .rotation3DEffect(.degrees(-26), axis: (x: 0, y: 1, z: 0), perspective: 0.2)
                .rotationEffect(.degrees(-5))
                .shadow(color: Theme.text.opacity(0.45), radius: 0.5).shadow(color: Theme.text.opacity(0.14), radius: 2, y: 1.5)
            }
        }
        .help(tools.map(\.rawValue).formatted(.list(type: .and).locale(english)))
        .accessibilityHidden(true)
    }
}

// MARK: words

/// ".codex › config.toml", starting from the home folder.
private func trail(_ file: URL, in home: URL) -> String {
    let folder = place(of: file.path, in: home)
    return folder == "Home folder" ? file.lastPathComponent : "\(folder) › \(file.lastPathComponent)"
}

extension Gear.Kind {
    var filter: String {
        switch self {
        case .skill, .plugin: "Skills"
        case .connector: "Connectors"
        case .agent: "Agents"
        case .instructions: "Instructions"
        }
    }
}

extension Gear {
    func facts(home: URL) -> [(name: String, value: String)] {
        var facts = [("Works in", readers.map { $0.isOff ? "\($0.name), turned off" : $0.name }.joined(separator: "\n"))]
        if kind == .connector {
            let runs = switch start {
            case .online(let site): site.map { "Online, at \($0)" } ?? "Online"
            case .here(let program): program.map { "On this Mac, with \($0)" } ?? "On this Mac"
            case nil: "Unknown"
            }
            facts += [("Kind", "MCP server"), ("Runs", runs)]
            if secrets > 0 { facts.append(("Private", "\(count(secrets, "value")), hidden here")) }
            return facts + [("Set in", settings.map { trail($0, in: home) }.joined(separator: "\n"))]
        }
        if let holds, !holds.isEmpty { facts.append(("Holds", holds)) }
        if kind == .instructions { facts.append(("For", project ?? "Every project")) }
        if kind == .skill || kind == .plugin {
            facts.append(("Used", !tools.contains(.claude) ? "Only Claude Code counts it" : uses.map { "\(count($0, "time")) by Claude Code" } ?? "Not counted yet"))
        }
        if let words, words > 0 { facts.append(("Each chat", "\(kind == .instructions ? "All of it" : kind == .plugin ? "Its descriptions" : "Its description"), \(count(words, "word"))")) }
        return facts + [("Where", place(of: file.path, in: home))]
    }
}

extension Gear.Signal {
    func words(for gear: Gear, among all: [Gear], home: URL) -> (title: String, text: String) {
        func names(_ tools: [Tool]) -> String { tools.map(\.rawValue).formatted(.list(type: .and).locale(english)) }
        switch self {
        case .twoVersions(let id):
            guard let other = all.first(where: { $0.id == id }) else { return ("Two versions", "The two are not the same.") }
            let only = other.tools.filter { !gear.tools.contains($0) }, who = only.isEmpty ? other.tools : only
            return ("Two versions", "\(names(who)) \(who.count == 1 ? "reads" : "read") another “\(gear.name)”, in \(place(of: other.file.path, in: home)). The two are not the same.")
        case .unused(let day):
            let isThisYear = Calendar.current.isDate(day, equalTo: .now, toGranularity: .year)
            let month = day.formatted(isThisYear ? .dateTime.month(.wide).locale(english) : .dateTime.month(.wide).year().locale(english))
            return ("Not used since \(month)", "Claude Code still reads its \(gear.kind == .plugin ? "descriptions" : "description") at the start of every conversation.")
        case .folderGone:
            let target = (try? FileManager.default.destinationOfSymbolicLink(atPath: gear.file.path)).map { URL(fileURLWithPath: $0, relativeTo: gear.file.deletingLastPathComponent()).standardizedFileURL }
            let what = gear.kind == .skill ? "folder" : "file"
            return ("Its \(what) is gone", target.map { "This is a link to “\($0.lastPathComponent)” in \(place(of: $0.path, in: home)), which no longer exists." } ?? "This is a link to a \(what) that no longer exists.")
        case .programGone:
            guard case .here(let program?) = gear.start else { return ("Its program is gone", "\(names(gear.tools)) can’t use this connector.") }
            return ("Its program is gone", "“\(program)” is no longer on this Mac, so \(names(gear.tools)) can’t use this connector.")
        case .tooLong(let lines): return (count(lines, "line"), "Claude Code advises fewer than 200: the longer it is, the less closely it is followed.")
        case .tooBig(let length): return (bytes(Double(length)), "Codex stops reading after the first 32 KB.")
        }
    }
}
