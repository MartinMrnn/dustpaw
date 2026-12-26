import SwiftUI

/// What the AI tools and the projects hold, in blocks that open down to a decision or a list.
struct DevView: View {
    @Environment(AIModel.self) private var ai

    var body: some View {
        ZStack {
            if let blocks = ai.blocks, blocks.count > 0 {
                BlocksView(root: blocks, words: { _ in DevBlocks.words }) { DevList(root: blocks, block: $0, state: $1) }
                .id(ai.lens).transition(.opacity)
            } else if ai.date == nil {
                Color.clear
            } else {
                Message(title: "Nothing to show", text: "Works with Claude Code, Codex, Grok Build and Antigravity, Homebrew, npm, Python and your Git projects.") { IconView(.package) }
            }
        }
        .animation(.easeOut(duration: 0.2), value: ai.lens)
        .modifier(ReadsAll())
    }
}

/// For the pages that show more than files.
struct ReadsAll: ViewModifier {
    @Environment(AIModel.self) private var ai
    @Environment(FilesModel.self) private var files

    func body(content: Content) -> some View {
        content
            .onAppear { files.open(); ai.open() }
            // Once all of the home folder has been read, in silence: what can go is worked out again.
            .onChange(of: files.hidden?.date, initial: true) { if let hidden = files.hidden { ai.open((files.scan?.pieces ?? []) + hidden.pieces) } }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in files.comeBack(); ai.comeBack() }
    }
}

/// The last page: a decision, or a list.
struct DevList: View {
    let root: Block, block: Block
    let state: Block.State?
    var body: some View {
        switch DevBlocks.opens(block) {
        case .copies, .finished, .builds, .temporary: DecideView(root: root, block: block, state: state)
        case .projects: ReposList(block: block, state: state)
        case .tools: ProgramsList(block: block, state: state)
        case .talks: ConversationsList(block: block)
        case .gear: GearList(block: block, state: state)
        case nil: EmptyView()
        }
    }
}

/// Next to the cat.
struct DevHead: View {
    @Environment(AIModel.self) private var ai
    @Environment(FilesModel.self) private var files
    @Environment(Model.self) private var model
    @Environment(Installers.self) private var installers

    var body: some View {
        BlocksHead(page: .dev, root: ai.blocks, eyebrow: "Your AI tools and your code", summary: summary, words: { _ in DevBlocks.words }, read: read, again: { files.readAgain(); ai.reload() }) {
            HStack(spacing: 8) {
                let page = page, isRoot = model.trail.isEmpty, holdsMore = page.programs.isEmpty && page.gear.isEmpty || page.isMixed
                // The way down is not the same.
                if isRoot || holdsMore { Choice(options: DevBlocks.Lens.allCases.map { ($0, $0.rawValue) }, chosen: Binding { ai.lens } set: { if $0 != ai.lens { model.open([]); ai.lens = $0 } }) }
                if isRoot || !holdsMore, ai.programs != nil { UpdateButton(programs: page.programs, gear: page.gear) }
                let unused = holdsMore || page.programs.isEmpty ? 0 : Installers.unused(page.programs, sizes: ai.sizes, ai.starter).orders.count
                if unused > 0 { Button("Remove \(unused)…") { installers.removeUnused(page.programs) }.buttonStyle(ActionButtonStyle()).fixedSize().help("Remove the tools nobody uses") }
            }
        }
    }

    /// What can be updated on this page, and whether it holds other things.
    private var page: (programs: [Program], gear: [Gear], isMixed: Bool) {
        func things(_ block: Block) -> [String] { block.parts.isEmpty ? block.things : block.parts.flatMap(things) }
        guard let block = ai.blocks?.way(model.trail).last else { return ([], [], false) }
        let wanted = Set(things(block)), programs = (ai.programs ?? []).filter { wanted.contains($0.id) }, gear = (ai.gear ?? []).filter { wanted.contains($0.id) }
        return (programs, gear, programs.count + gear.count < wanted.count || !programs.isEmpty && !gear.isEmpty)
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
    let root: Block, block: Block
    @State private var isListed: Bool
    private let state: Block.State?
    @Environment(AIModel.self) private var ai

    init(root: Block, block: Block, state: Block.State?) { (self.root, self.block, self.state) = (root, block, state); _isListed = State(initialValue: state == .inUse || state == .unknown) }

    var body: some View {
        let wanted = Set(block.things), dossier = Dossier((ai.leftovers ?? []).filter { wanted.contains($0.id) })
        if let dossier, !isListed {
            DossierView(root: root, dossier: dossier) { isListed = true }
        } else {
            VStack(spacing: 8) {
                if let dossier { NoticeLine(text: "\(brief(dossier.bytes)) can go: nothing uses it.", link: "See why") { isListed = false }.padding(.horizontal, 24) }
                if DevBlocks.opens(block) == .builds || DevBlocks.opens(block) == .temporary { LeftoversList(block: block, state: state) } else { ReposList(block: block, state: state) }
            }
        }
    }
}
