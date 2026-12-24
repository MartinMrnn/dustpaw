import SwiftUI

/// The tools that run by name in a terminal, and what keeps each one useful.
struct ProgramsView: View {
    @Environment(AIModel.self) private var ai
    @Environment(Trash.self) private var trash

    var body: some View {
        BrowseView(listing, remove: remove) { entry in
            if let program = ai.programs?.first(where: { $0.id == entry.id }) { ProgramDetails(program: program, remove: entry.canLeave ? { remove(entry) } : nil) }
        }
        .onAppear { ai.open(.programs) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in ai.comeBack(to: .programs) }
    }

    private func remove(_ entry: Entry) {
        guard let program = ai.programs?.first(where: { $0.id == entry.id }) else { return }
        trash.move(program.name, program.items, risks: program.risks)
    }

    private var listing: Listing {
        let all = (ai.programs ?? []).sorted { ($0.name, $0.id) < ($1.name, $1.id) }, sizes = all.compactMap { ai.sizes[$0.id] }
        return Listing(
            title: Page.programs.rawValue, summary: all.isEmpty ? "Tools without a window, that you or your AI run by name" : count(all.count, "tool") + (sizes.count == all.filter { $0.weighed != [] }.count ? ", \(total(sizes))" : ""),
            value: "Last used", sort: .value, filters: ["Homebrew", "npm", "Python", "Others"].filter { name in all.contains { $0.filter == name } }, things: "tools",
            empty: .init(icon: .terminalMenu, title: "No tools found", text: "Works with Homebrew, npm, pnpm, Bun, uv, pipx, pip, Rust and Go."),
            progress: ai.programs == nil ? ("Looking for command line tools", "") : nil,
            entries: all.map { one in
                Entry(id: one.id, name: one.name, detail: one.installer?.rawValue ?? "Installer unknown", value: one.use.words, order: one.use.order,
                      size: ai.sizes[one.id].map(Double.init), filters: [one.filter], tools: one.tools, isFlagged: one.signal() != nil, canLeave: !one.items.isEmpty)
            })
    }
}

private struct ProgramDetails: View {
    let program: Program
    let remove: (() -> Void)?
    @Environment(AIModel.self) private var ai

    var body: some View {
        if let about = program.about, !about.isEmpty { Text(Conversation.excerpt(about)).font(Theme.caption).foregroundStyle(Theme.secondary).textSelection(.enabled) }
        if let words = program.signal()?.words(for: program, home: ai.home.resolvingSymlinksInPath()) { Caution(title: words.title, text: words.text) }
        Facts(program.facts(home: ai.home.resolvingSymlinksInPath()))
        if let command = program.command {
            VStack(alignment: .leading, spacing: 6) {
                Text("To delete it, paste this in Terminal.").font(Theme.caption).foregroundStyle(Theme.secondary)
                CommandToCopy(command: command).id(command)
            }
        } else if remove == nil, program.neededBy.isEmpty {
            Text(program.installer == nil ? "Dustpaw doesn’t know what installed it, so it can’t say how to delete it." : "Dustpaw can’t say how to delete it safely.").font(Theme.caption).foregroundStyle(Theme.secondary)
        }
        FileButtons(url: program.file, openTitle: nil, missing: { ai.reload(.programs) }, remove: remove)
    }
}

/// Dustpaw never runs it itself.
private struct CommandToCopy: View {
    let command: String
    @State private var isCopied = false

    var body: some View {
        HStack(spacing: 6) {
            Text(command).font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            Button(isCopied ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                isCopied = true
            }
            .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent)
        }
        .padding(.leading, 9).padding(.trailing, 10).padding(.vertical, 7)
        .background(.white, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line) }
    }
}

// MARK: words

extension Program {
    /// What is weighed: its folder, unless something else was named.
    var weighed: [URL] { parts ?? [file] }

    /// Asked before the Trash.
    var risks: [String] { installer == nil && !isGone ? ["Dustpaw doesn’t know what installed it: this may be the only copy."] : [] }

    var filter: String {
        switch installer {
        case .homebrew: "Homebrew"
        case .npm: "npm"
        case .uv, .pipx, .pip: "Python"
        default: "Others"
        }
    }

    func facts(home: URL) -> [(name: String, value: String)] {
        var facts = [("Installed by", installer?.rawValue ?? "Unknown, it left no note")]
        if let version { facts.append(("Version", version)) }
        if let installed { facts.append(("Installed", date(installed))) }
        if !commands.isEmpty { facts.append((installer == .pip ? "Asked for" : "Type", commands.count > 4 ? commands.prefix(3).joined(separator: ", ") + " and \(commands.count - 3) more" : commands.joined(separator: ", "))) }
        if others > 0 { facts.append(("Came along", count(others, "other"))) }
        if !neededBy.isEmpty { facts.append(("Needed by", neededBy.joined(separator: "\n"))) }
        return facts + [("Where", place(of: file.path, in: home))]
    }
}

extension Program.Use {
    var words: String {
        switch self {
        case .unknown: "–"
        case .never: "Never"
        case .last(let day): shortDay(day)
        }
    }
    var order: Double {
        switch self {
        case .unknown: -.infinity
        case .never: 0
        case .last(let day): day.timeIntervalSince1970
        }
    }
}

extension Program.Signal {
    func words(for program: Program, home: URL) -> (title: String, text: String) {
        switch self {
        case .never(let day): return ("Never used", "It hasn’t been run by name since it was installed or updated, on \(shortDay(day)).")
        case .unused(let day): return ("Not used since \(month(day))", "It hasn’t been run by name since then.")
        case .gone:
            let target = (try? FileManager.default.destinationOfSymbolicLink(atPath: program.file.path)).map { URL(fileURLWithPath: $0, relativeTo: program.file.deletingLastPathComponent()).standardizedFileURL }
            return ("Its program is gone", target.map { "This is a link to “\($0.lastPathComponent)” in \(place(of: $0.path, in: home)), which no longer exists." } ?? "This is a link to a program that no longer exists.")
        }
    }
}
