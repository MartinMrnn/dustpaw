import SwiftUI

/// What the AI tools and the projects hold, in blocks that open down to a decision or a list.
struct DevView: View {
    @Environment(AIModel.self) private var ai
    @Environment(FilesModel.self) private var files

    /// What was found in the home folder, once all of it has been read.
    private var pieces: [Piece]? { files.hidden.map { (files.scan?.pieces ?? []) + $0.pieces } }

    var body: some View {
        ZStack {
            if let blocks = ai.blocks, blocks.count > 0 {
                BlocksView(root: blocks, words: DevBlocks.words) { block, state in
                    switch DevBlocks.opens(block) {
                    case .copies, .finished, .builds, .temporary: DecideView(block: block, state: state)
                    case .projects: ReposList(block: block, state: state)
                    case .tools: ProgramsList(block: block, state: state)
                    case .talks: ConversationsList(block: block)
                    case .gear: GearList(block: block, state: state)
                    case nil: EmptyView()
                    }
                }
                .id(ai.lens).transition(.opacity)
            } else if ai.date == nil {
                Color.clear
            } else {
                Message(title: "Nothing to show", text: "Works with Claude Code, Codex, Grok Build and Antigravity, Homebrew, npm, Python and your Git projects.") { IconView(.package) }
            }
        }
        .animation(.easeOut(duration: 0.2), value: ai.lens)
        .onAppear { files.read(olderThan: 3600); ai.open() }
        // Read by the Files page, in silence: what can go is worked out again.
        .onChange(of: files.hidden?.date, initial: true) { if let pieces { ai.open(pieces) } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in ai.comeBack() }
    }
}

/// Next to the cat.
struct DevHead: View {
    @Environment(AIModel.self) private var ai
    @Environment(FilesModel.self) private var files
    @Environment(Model.self) private var model

    var body: some View {
        BlocksHead(page: .dev, root: ai.blocks, eyebrow: "Your AI tools and your code", summary: summary, words: DevBlocks.words, read: read, again: { files.readAgain(); ai.reload() }) {
            // The way down is not the same.
            Choice(options: DevBlocks.Lens.allCases.map { ($0, $0.rawValue) }, chosen: Binding { ai.lens } set: { if $0 != ai.lens { model.open([]); ai.lens = $0 } })
        }
    }

    private var read: LastReading {
        if let date = ai.date { return ai.isReading ? .going("Reading") : .done(date) }
        return .going(ai.programs == nil ? "Looking at your tools" : files.scan == nil ? "Looking for your projects: \(count(files.seen, "file")) read" : "Looking at your projects")
    }

    /// "53.5 GB in 4 families. 36 GB is no longer used."
    private func summary(_ block: Block) -> [String] {
        let size = brief(block.bytes), unused = block.sizes[.unused].map { "\(brief($0)) is no longer used." }
        guard block == ai.blocks else { return [block.line, block.counts[.unused] == block.count ? "\(size), no longer used." : unused.map { _ in "\(brief(block.sizes[.unused]!)) of \(size) is no longer used." } ?? "\(size)."] }
        let tools = block.parts.count { if case .tool = $0.owner { true } else { false } }
        return [ai.lens == .family ? "\(size) in \(block.parts.count == 1 ? "1 family" : "\(block.parts.count) families")." : "\(size), from \(count(tools, "AI tool"))\(block.parts.contains { $0.owner == .you } ? " and you" : "")."] + [unused].compactMap { $0 }
    }
}

/// What can go in a block, and why. Then each thing, for who wants to look.
private struct DecideView: View {
    let block: Block
    @State private var isListed: Bool
    private let state: Block.State?
    @Environment(AIModel.self) private var ai

    init(block: Block, state: Block.State?) { (self.block, self.state) = (block, state); _isListed = State(initialValue: state == .inUse || state == .unknown) }

    var body: some View {
        let wanted = Set(block.things), dossier = Dossier((ai.leftovers ?? []).filter { wanted.contains($0.id) })
        if let dossier, !isListed {
            DossierView(dossier: dossier) { isListed = true }
        } else {
            VStack(spacing: 8) {
                if let dossier { NoticeLine(text: "\(brief(dossier.bytes)) can go: nothing uses it.", link: "See why") { isListed = false }.padding(.horizontal, 24) }
                if DevBlocks.opens(block) == .builds || DevBlocks.opens(block) == .temporary { LeftoversList(block: block, state: state) } else { ReposList(block: block, state: state) }
            }
        }
    }
}
