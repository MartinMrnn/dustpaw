import SwiftUI

/// The tools that run by name in a terminal, and what keeps each one useful.
struct ProgramsList: View {
    let block: Block
    let state: Block.State?
    @Environment(AIModel.self) private var ai
    @Environment(Trash.self) private var trash
    @Environment(Installers.self) private var installers

    var body: some View {
        BrowseView(listing, filter: state.flatMap { DevBlocks.words.names[$0] }, remove: remove) { entry in
            if let program = ai.programs?.first(where: { $0.id == entry.id }) { ProgramDetails(program: program, remove: entry.canLeave ? { remove(entry) } : nil, update: { installers.update([program], []) }) }
        }
    }

    private func remove(_ entry: Entry) {
        guard let program = ai.programs?.first(where: { $0.id == entry.id }) else { return }
        if program.items.isEmpty { installers.remove([program]) } else { trash.move(program.title, program.items, risks: program.risks) }
    }

    private var listing: Listing {
        let wanted = Set(block.things), isLanguage = DevBlocks.opens(block) == .languages
        return Listing(
            value: "Last used", sort: .value, filters: block.filters + late(block), things: isLanguage ? "versions" : "tools", empty: .init(icon: isLanguage ? .code : .terminalMenu, title: "Nothing left"),
            entries: (ai.programs ?? []).filter { wanted.contains($0.id) }.sorted { isLanguage ? $0.title.compare($1.title, options: .numeric) == .orderedDescending : ($0.name, $0.id) < ($1.name, $1.id) }.map { one in
                let removal = one.removal(ai.starter)
                return Entry(id: one.id, name: one.title, detail: [one.installer?.rawValue ?? one.maker ?? "By hand", one.newer(ai.newest).map { one.version == nil ? "Has an update" : "\(one.version!) → \($0)" }].compactMap { $0 }.joined(separator: " · "), value: one.use.words, order: one.use.order,
                      size: ai.sizes[one.id].map(Double.init), filters: Optional(one.state()).filters.union(one.newer(ai.newest) == nil ? [] : [updateFilter]), tools: one.tools, canLeave: removal.isOurs, leaving: removal.title)
            })
    }
}

private struct ProgramDetails: View {
    let program: Program
    let remove: (() -> Void)?
    let update: () -> Void
    @Environment(AIModel.self) private var ai

    var body: some View {
        if let about = program.about, !about.isEmpty { Text(Conversation.excerpt(about)).font(Theme.caption).foregroundStyle(Theme.secondary).textSelection(.enabled) }
        if let words = program.signal()?.words(for: program, home: ai.home.resolvingSymlinksInPath()) { Caution(title: words.title, text: words.text) }
        Facts(program.facts(home: ai.home.resolvingSymlinksInPath()) + (updateWords(program, ai.newest).map { [("Updates", $0)] } ?? []))
        if let version = program.newer(ai.newest) {
            switch program.update(to: version, ai.starter) {
            case .run: Button("Update…", action: update).buttonStyle(ActionButtonStyle(kind: .primary))
            case .copy(let command): VStack(alignment: .leading, spacing: 6) { Text("To update it, paste this in Terminal.").font(Theme.caption).foregroundStyle(Theme.secondary); CommandToCopy(command: command).id(command) }
            case .trash, .never: EmptyView()
            }
        }
        if program.installer == nil, program.language == nil, !program.isGone, program.neededBy != ["Dustpaw"] {
            Text("No installer keeps track of it, so Dustpaw can’t see its updates. If it doesn’t update itself, run the command that installed it again.").font(Theme.caption).foregroundStyle(Theme.secondary)
        }
        let removal = program.removal(ai.starter)
        if case .copy(let command) = removal {
            VStack(alignment: .leading, spacing: 6) {
                Text("To delete it, paste this in Terminal.").font(Theme.caption).foregroundStyle(Theme.secondary)
                CommandToCopy(command: command).id(command)
            }
        } else if remove == nil, program.neededBy != ["Dustpaw"] {
            Text(program.installer == .apple ? "It comes and goes with Apple’s developer tools." : !program.neededBy.isEmpty ? "To delete it, first remove what needs it." : program.installer == nil ? "Dustpaw doesn’t know what installed it, so it can’t say how to delete it." : "Dustpaw can’t say how to delete it safely.").font(Theme.caption).foregroundStyle(Theme.secondary)
        }
        FileButtons(url: program.file, openTitle: nil, missing: { ai.forgetMissing() }, remove: remove, removeTitle: removal.title)
    }
}

/// For what Dustpaw does not do itself.
struct CommandToCopy: View {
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

let updateFilter = "Has an update"
func late(_ block: Block) -> [String] { block.updates > 0 ? [updateFilter] : [] }

extension Way {
    /// Whether Dustpaw has a button for it.
    var isOurs: Bool { switch self { case .run, .trash: true; case .copy, .never: false } }
    var title: String { if case .run = self { "Remove…" } else { "Move to Trash" } }
}

extension Program {
    /// What is weighed: its folder, unless something else was named.
    var weighed: [URL] { parts ?? [file] }

    /// Asked before the Trash.
    var risks: [String] { installer == nil && !isGone ? ["Dustpaw doesn’t know what installed it: this may be the only copy."] : [] }

    var filter: String {
        switch installer {
        case .homebrew: "Homebrew"
        case .npm: "npm"
        case .uv, .pipx, .pip: "Python tools"
        case nil: "By hand"
        default: "Others"
        }
    }
    /// What is under its filter.
    var filterAbout: String {
        switch installer {
        case .homebrew: "Installed by Homebrew, with what each one needs to run."
        case .npm: "Written in JavaScript, and installed by npm."
        case .uv, .pipx, .pip: "Written in Python, and installed by uv, pipx or pip."
        case nil: "They came from a script or a download: no installer keeps track of them."
        default: "Installed by pnpm, Bun, Rust or Go."
        }
    }

    func facts(home: URL) -> [(name: String, value: String)] {
        var facts = [("Installed by", installer?.rawValue ?? "A script or a download")]
        if let maker { facts.append(("Made by", maker)) }
        if let version { facts.append(("Version", version)) }
        if let installed { facts.append(("Installed", date(installed))) }
        if !commands.isEmpty { facts.append((installer == .pip ? "Asked for" : "Type", commands.count > 4 ? commands.prefix(3).joined(separator: ", ") + " and \(commands.count - 3) more" : commands.joined(separator: ", "))) }
        if others > 0 { facts.append(("Came along", count(others, "other"))) }
        if !neededBy.isEmpty { facts.append(("Needed by", (neededBy.count > 6 ? neededBy.prefix(5) + ["\(neededBy.count - 5) others"] : neededBy).joined(separator: "\n"))) }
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
        case .never(let day): return ("Never used", "Neither you nor your AI tools have run it since it was installed or updated, on \(shortDay(day)).")
        case .unused(let day): return ("Not used since \(month(day))", "Neither you nor your AI tools have run it since then.")
        case .gone:
            let target = (try? FileManager.default.destinationOfSymbolicLink(atPath: program.file.path)).map { URL(fileURLWithPath: $0, relativeTo: program.file.deletingLastPathComponent()).standardizedFileURL }
            return ("Its program is gone", target.map { "This is a link to “\($0.lastPathComponent)” in \(place(of: $0.path, in: home)), which no longer exists." } ?? "This is a link to a program that no longer exists.")
        }
    }
}
