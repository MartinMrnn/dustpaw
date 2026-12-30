import SwiftUI

/// What the AI tools and the projects hold, in blocks that open down to a decision or a list.
struct DevView: View {
    @Environment(AIModel.self) private var ai

    var body: some View {
        ZStack {
            if let blocks = ai.blocks, !blocks.parts.isEmpty {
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
        case .tools, .languages: ProgramsList(block: block, state: state)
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
    @Environment(\.isNarrow) private var isNarrow
    @State private var width = 0.0

    var body: some View {
        BlocksHead(page: .dev, root: ai.blocks, eyebrow: "Your AI tools and your code", summary: summary, words: { _ in DevBlocks.words }, read: read, again: { files.readAgain(); ai.reload() }) {
            HStack(spacing: 8) {
                let page = page
                // Agents, connectors and instructions have nothing to update.
                let programs = page.programs.filter(\.canUpdate), gear = page.gear.filter(\.canUpdate), hasUpdates = programs.count + gear.count > 0
                // Further in, they would lead out of the page.
                if model.trail.isEmpty {
                    // Below this width, the names of both buttons would cut the title.
                    TourButton(hasRoom: !hasUpdates || width >= 640)
                    Choice(options: DevBlocks.Lens.allCases.map { ($0, $0.rawValue) }, chosen: Binding { ai.lens } set: { if $0 != ai.lens { ai.lens = $0 } })
                }
                // While the tour says its name, this one keeps its date for the pointer.
                if hasUpdates { UpdateButton(programs: programs, gear: gear).environment(\.isNarrow, isNarrow || model.isTourCalling) }
            }
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .onAppear { model.callForTour() }
    }

    /// The tools and the gear of this page, among other things.
    private var page: (programs: [Program], gear: [Gear]) {
        func things(_ block: Block) -> [String] { block.parts.isEmpty ? block.things : block.parts.flatMap(things) }
        guard let block = ai.blocks?.way(model.trail).last else { return ([], []) }
        let wanted = Set(things(block))
        return ((ai.programs ?? []).filter { wanted.contains($0.id) }, (ai.gear ?? []).filter { wanted.contains($0.id) })
    }

    private var read: LastReading {
        if let date = ai.date { return ai.isReading ? .going("Reading") : .done(date) }
        return .going(ai.programs == nil ? "Looking at your tools" : files.scan == nil ? "Looking for your projects: \(count(files.seen, "file")) read" : "Looking at your projects")
    }

    /// "53.5 GB in 4 types. 36 GB is no longer used."
    private func summary(_ block: Block) -> [String] {
        if block.parts.contains(where: \.isComing) { return block.bytes == 0 ? ["Each size shows up once it is read."] : ["\(brief(block.bytes)) so far.", "The rest is on its way."] }
        let size = brief(block.bytes), unused = block.sizes[.unused].map { "\(brief($0)) is no longer used." }
        guard block == ai.blocks else { return [block.line, block.counts[.unused] == block.count ? "\(size), no longer used." : unused.map { _ in "\(brief(block.sizes[.unused]!)) of \(size) is no longer used." } ?? "\(size)."] }
        let tools = block.parts.count { if case .tool = $0.owner { true } else { false } }
        return [ai.lens == .family ? "\(size) in \(count(block.parts.count, "type"))." : "\(size), from \(count(tools, "AI tool"))\(block.parts.contains { $0.owner == .you } ? " and you" : "")."] + [unused].compactMap { $0 }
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
