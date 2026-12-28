import SwiftUI

/// What the colours stand for on a page.
struct BlockWords: Equatable {
    /// In the legend, and in the filters of the lists.
    let names: [Block.State: String]
    /// After a size, above its part of a column. The next ones are for narrow columns.
    let labels: [Block.State: [String]]
    func label(_ state: Block.State) -> String { labels[state]?.first ?? "" }
}

extension Block.State {
    var fill: Color { self == .unused ? Theme.solid : self == .inUse ? Theme.idle : Theme.track }
    var ink: Color { self == .unused ? .white : Color(light: 0x3B434C, dark: 0xE1E4E8) }
}

/// One colour, flat or hatched.
struct Paint: View {
    let state: Block.State
    let radius: Double
    var body: some View {
        RoundedRectangle(cornerRadius: radius).fill(state.fill)
            .overlay { if state == .unknown { Hatch().stroke(Color(light: 0xBFC7D0, dark: 0x5B616A), lineWidth: 1.25).clipShape(.rect(cornerRadius: radius)) } }
    }
}
struct Hatch: Shape {
    func path(in rect: CGRect) -> Path {
        Path { for x in stride(from: rect.minX - rect.height, to: rect.maxX, by: 6) { $0.move(to: CGPoint(x: x, y: rect.maxY)); $0.addLine(to: CGPoint(x: x + rect.height, y: rect.minY)) } }
    }
}
struct Swatch: View {
    let state: Block.State
    var body: some View { Paint(state: state, radius: 3).frame(width: 11, height: 11).accessibilityHidden(true) }
}

/// Where a word or a bar will be. It breathes slowly until it is there.
struct Coming: View {
    var width: CGFloat?
    let height: CGFloat
    var radius: CGFloat = 5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        RoundedRectangle(cornerRadius: radius).fill(Theme.line).frame(width: width, height: height)
            .phaseAnimator(reduceMotion ? [0.8] : [1, 0.4]) { $0.opacity($1) } animation: { _ in .easeInOut(duration: 0.9) }
            .accessibilityHidden(true)
    }
}

/// Blocks that open one into the other, down to a list. Where it is belongs to the model: the menu and the way on top change it too.
struct BlocksView<List: View>: View {
    let root: Block
    let words: (Block) -> BlockWords
    /// Out by a block that another page lists.
    var follow: (Model.Place) -> Void = { _ in }
    /// For a block without parts or a day, and the colour someone clicked.
    @ViewBuilder let list: (Block, Block.State?) -> List

    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The page on screen. While one grows out of another, both: the one that grows is last.
    @State private var levels: [[String]] = []
    @State private var progress = 1.0
    /// The last zoom that started: an older one that ends changes nothing.
    @State private var turn = 0

    private static var margin: CGSize { CGSize(width: 24, height: 18) }
    /// Room for the outline of a block that touches the top of the page.
    private static var top: CGFloat { 4 }

    var body: some View {
        GeometryReader { geo in
            let room = CGSize(width: geo.size.width - 2 * Self.margin.width, height: geo.size.height - Self.margin.height - Self.top), levels = levels.isEmpty ? [model.trail] : levels
            ZStack {
                ForEach(levels, id: \.self) { trail in
                    let isOver = trail == levels.last
                    page(trail, room).modifier(Zoom(progress: progress, isOver: isOver, from: levels.count == 2 && !reduceMotion ? origin(of: levels[1], in: levels[0], room) : nil))
                }
            }
            .allowsHitTesting(levels.count == 1)
            .clipped()
        }
        .onChange(of: model.trail) { move(from: $0, to: $1) }
        // The page goes back into its block under the fingers.
        .modifier(SwipesBack {
            guard levels.count < 2, let place = model.behind(root) else { return false }
            // Out by a door, the page has nothing to go back into.
            if place.page == model.page { (levels, progress) = ([place.trail, model.trail], 1) }
            return true
        } move: { far in
            if levels.count == 2 { progress = 1 - far }
        } end: { isBack in
            if isBack { model.goBack(root) } else if levels.count == 2 { settle(on: levels[1], at: 1) }
        })
        // Above any list: the arrows alone belong to it.
        .background { Button("Go up") { if let above = root.steps(model.trail).last { model.open(above) } }.keyboardShortcut(.upArrow, modifiers: .command).opacity(0).accessibilityHidden(true) }
    }

    @ViewBuilder private func page(_ trail: [String], _ room: CGSize) -> some View {
        let block = root.way(trail).last!
        if block.parts.isEmpty || block.isStory, block != root {
            list(block, model.state)
        } else {
            let shelf = Shelf(of: block, in: room)
            ZStack(alignment: .topLeading) {
                ForEach(shelf.notes.indices, id: \.self) { index in
                    let note = shelf.notes[index]
                    Text(note.text).font(note.isHead ? Theme.caption : .system(size: 14)).foregroundStyle(note.isHead ? Theme.secondary : Theme.secondary.opacity(0.55)).monospacedDigit()
                        .padding(.horizontal, note.isHead ? 2 : 10).padding(.top, note.isHead ? 0 : 8).frame(width: note.frame.width, alignment: .leading).offset(x: note.frame.minX, y: note.frame.minY).accessibilityHidden(true)
                }
                ForEach(shelf.columns) { column in
                    ZStack { if let short = column.short { SquareView(column: column, short: short, words: words(column.block)) { open(trail, column, nil) }.equatable() } else { ColumnView(column: column, words: words(column.block)) { open(trail, column, $0) }.equatable() } }
                        .frame(width: column.frame.width, height: column.frame.height).offset(x: column.frame.minX, y: column.frame.minY)
                }
                Pointing(shelf: shelf, room: room, words: words) { aim in
                    if let column = shelf.column(aim) { open(trail, column, aim.slice.map { column.bars[$0].slice }) }
                }
            }
            .frame(width: room.width, height: room.height, alignment: .topLeading)
            // All of them together: a new block changes the scale of the others. Not when the window changes size: the bars would run after it.
            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: block)
            .padding(.horizontal, Self.margin.width).padding(.top, Self.top).padding(.bottom, Self.margin.height)
        }
    }

    private func open(_ trail: [String], _ column: Shelf.Column, _ slice: Block.Slice?) {
        guard !column.block.isComing else { return }
        if let door = column.block.door { return follow(.init(page: door.page, trail: door.trail + [slice?.part].compactMap { $0 })) }
        model.open(root.opened(trail + [column.id, slice?.part].compactMap { $0 }), state: slice?.state)
    }

    private func origin(of child: [String], in parent: [String], _ room: CGSize) -> CGRect? {
        let above = root.way(parent).last!
        guard child.starts(with: parent), !above.isStory else { return nil }
        return Shelf(of: above, in: room).frame(of: child.dropFirst(parent.count))?.offsetBy(dx: Self.margin.width, dy: Self.top)
    }

    private func move(from old: [String], to new: [String]) {
        let isUp = old.starts(with: new), both = isUp ? [new, old] : [old, new]
        // Two fingers may already have brought it part of the way.
        if levels != both { (levels, progress) = (both, isUp ? 1 : 0) }
        settle(on: new, at: isUp ? 0 : 1)
    }
    private func settle(on trail: [String], at end: Double) {
        turn += 1
        let now = turn
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.45)) { progress = end } completion: {
            guard now == turn else { return }
            levels = [trail]; progress = 1
        }
    }
}

/// The page that opens grows out of its block, over the one it was in. Nothing in either is worked out again.
private struct Zoom: ViewModifier, Animatable {
    var progress: Double
    let isOver: Bool
    /// Nil for a plain fade.
    let from: CGRect?
    nonisolated var animatableData: Double { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        let window = Window(progress: progress, from: isOver ? from : nil)
        content
            .opacity(!isOver ? 1 - progress : from == nil ? progress : min(1, max(0, (progress - 0.35) / 0.5)))
            // It fades where it starts: on the way back, the block shows through before the end.
            .background { if isOver, from != nil, progress < 1 { window.fill(Theme.background).opacity(min(1, progress * 4)) } }
            .clipShape(window)
            .scaleEffect(isOver || from == nil ? 1 : 1 + progress * 0.08)
    }
}
private struct Window: Shape {
    let progress: Double
    let from: CGRect?
    func path(in rect: CGRect) -> Path {
        guard let from, progress < 1 else { return Path(rect) }
        func between(_ a: Double, _ b: Double) -> Double { a + (b - a) * progress }
        let frame = CGRect(x: between(from.minX, rect.minX), y: between(from.minY, rect.minY), width: max(0, between(from.width, rect.width)), height: max(0, between(from.height, rect.height)))
        return Path(roundedRect: frame, cornerRadius: min(between(13, 0), frame.height / 2))
    }
}

/// A block: what it is on top, how much of it is in each colour at the bottom.
private struct ColumnView: View, Equatable {
    let column: Shelf.Column
    let words: BlockWords
    /// Nil for the whole block.
    let open: (Block.Slice?) -> Void
    /// What it does follows from what it shows.
    nonisolated static func == (a: Self, b: Self) -> Bool { a.column == b.column && a.words == b.words }

    private var block: Block { column.block }

    var body: some View {
        let width = column.frame.width
        let line: String = block.isComing ? "Reading…" : block.door == nil ? block.line : ""
        let more: String = if let door = block.door { "\(door.page.rawValue) →" } else { block.updates > 0 ? " \(count(block.updates, "update"))." : "" }
        ZStack(alignment: .topLeading) {
            if block.door == nil { RoundedRectangle(cornerRadius: 13).fill(Theme.backdrop) } else { DoorEdge(radius: 13) }
            HStack(spacing: 6) {
                if let owner = block.owner, width >= 124 { OwnerMark(owner: owner, size: 32) }
                else if let icon = block.icon, width >= 124 { IconView(icon).foregroundStyle(Theme.accent).frame(width: 32, height: 32).background(Theme.selection, in: .rect(cornerRadius: 9)) }
                Group { if block.isComing { Coming(width: 52, height: 15) } else { Text(brief(block.bytes)).font(.system(size: 19, weight: .semibold)).tracking(-0.3).monospacedDigit().minimumScaleFactor(0.7).contentTransition(.numericText()) } }
                    .frame(maxWidth: .infinity, alignment: width >= 124 ? .trailing : .leading)
            }
            .frame(height: 32).padding(.horizontal, 12).offset(y: 12)
            VStack(alignment: .leading, spacing: 3) {
                // On two lines rather than cut, but never in the middle of a word.
                ViewThatFits(in: .horizontal) {
                    Text(block.name).fixedSize()
                    Text(block.name).lineLimit(block.name.contains(" ") ? 2 : 1).minimumScaleFactor(0.8)
                }
                .font(.system(size: 15, weight: .semibold)).layoutPriority(1)
                (Text(line) + Text(more).fontWeight(.medium).foregroundColor(Theme.accent)).font(.system(size: 12.5)).foregroundStyle(Theme.secondary).lineLimit(2).minimumScaleFactor(0.8)
                OwnerMarks(marks: block.marks, size: 18).padding(.top, 3).padding(.leading, -1).layoutPriority(1)
            }
            // What its name takes, the line under it gives.
            .frame(maxWidth: .infinity, alignment: .leading).frame(maxHeight: (block.marks.isEmpty ? Shelf.head : Shelf.tall) - 57, alignment: .top).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).offset(y: 55)
            if block.isComing {
                VStack(spacing: 2) { Coming(height: column.frame.height * 0.16, radius: 6); Coming(height: 14, radius: 6) }
                    .padding(CGFloat(Shelf.inset)).frame(maxHeight: .infinity, alignment: .bottom)
            }
            ForEach(column.labels, id: \.state) { label in
                ViewThatFits(in: .horizontal) {
                    ForEach(words.labels[label.state] ?? [], id: \.self) { text in part(label, text).fixedSize() }
                    part(label, "")
                }
                .frame(width: max(0, width - 22), alignment: .leading).offset(x: 12, y: label.y)
            }
            ForEach(column.bars, id: \.slice.key) { bar in
                Paint(state: bar.slice.state, radius: min(6, bar.frame.height / 2))
                    .overlay(alignment: .topLeading) {
                        if bar.frame.height >= 20 { Text(bar.slice.name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(bar.slice.state.ink).lineLimit(bar.frame.height >= 40 ? 2 : 1).minimumScaleFactor(0.85).padding(.horizontal, width < 124 ? 7 : 10).padding(.top, min(6, (bar.frame.height - 16) / 2)) }
                    }
                    .frame(width: max(0, bar.frame.width), height: bar.frame.height).offset(x: bar.frame.minX, y: bar.frame.minY)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(block, words)).accessibilityHint(block.about)
        .accessibilityAddTraits(block.isComing ? .updatesFrequently : .isButton)
        .accessibilityAction { open(nil) }
        .accessibilityActions { ForEach(column.bars.filter { $0.slice.part != nil }, id: \.slice.key) { bar in Button("Open \(bar.slice.name), \(words.names[bar.slice.state] ?? "")") { open(bar.slice) } } }
    }

    private func part(_ label: Shelf.Label, _ text: String) -> Text {
        Text(brief(label.bytes)).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.text) + Text(text.isEmpty ? "" : " " + text).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
    }

    /// "Projects, 34.2 GB, 29.5 GB no longer used". A door says where it leads.
    nonisolated static func spoken(_ block: Block, _ words: BlockWords) -> String {
        if block.isComing { return "\(block.name), being read" }
        let said = ([block.name, brief(block.bytes)] + [Block.State.unused, .unknown].compactMap { state in block.sizes[state].map { "\(brief($0)) \(words.label(state))" } }).joined(separator: ", ")
        return block.door.map { "\(said), opens \($0.page.rawValue)" } ?? said
    }
}
/// Around what leads to another page.
struct DoorEdge: View {
    let radius: CGFloat
    var ink = Color(light: 0xA9B8CB, dark: 0x596069)
    var body: some View { RoundedRectangle(cornerRadius: radius).strokeBorder(ink, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
}
/// A month or a day: its size, and a bar for each colour.
private struct SquareView: View, Equatable {
    let column: Shelf.Column
    let short: String
    let words: BlockWords
    let open: () -> Void
    nonisolated static func == (a: Self, b: Self) -> Bool { a.column == b.column && a.words == b.words }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 11).fill(Theme.backdrop)
            HStack(alignment: .top, spacing: 2) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(short).font(.system(size: 14, weight: .semibold))
                    if column.block.isComing { Coming(width: 40, height: 9, radius: 4).padding(.top, 4) } else { Text(brief(column.block.bytes)).font(.system(size: 12)).foregroundStyle(Theme.secondary).contentTransition(.numericText()) }
                }
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if let owner = column.block.owner { OwnerMark(owner: owner, size: 18) }
            }
            .padding(.leading, 10).padding(.trailing, 8).padding(.top, 7)
            ForEach(column.bars, id: \.slice.state) { bar in
                Paint(state: bar.slice.state, radius: min(5, bar.frame.height / 2)).frame(width: max(0, bar.frame.width), height: bar.frame.height).offset(x: bar.frame.minX, y: bar.frame.minY)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(spoken(column.block, words)).accessibilityAddTraits(column.block.isComing ? .updatesFrequently : .isButton).accessibilityAction { open() }
    }
}
/// For the tests: what VoiceOver says.
func spoken(_ block: Block, _ words: BlockWords) -> String { ColumnView.spoken(block, words) }

private extension Block.Slice { var key: String { "\(state.rawValue) \(part ?? "")" } }

/// The pointer and the arrows, over the blocks: they draw a ring and a small card, never the page.
private struct Pointing: View {
    let shelf: Shelf
    let room: CGSize
    let words: (Block) -> BlockWords
    let open: (Aim) -> Void
    @State private var patience = Patience()
    @State private var wait: Task<Void, Never>?
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(.rect)
            if let aim = patience.aim, let frame = shelf.frame(of: aim) {
                RoundedRectangle(cornerRadius: aim.slice == nil ? 16 : min(9, frame.height / 2 + 3)).strokeBorder(Theme.accent, lineWidth: 2)
                    .background { RoundedRectangle(cornerRadius: aim.slice == nil ? 15 : min(8, frame.height / 2 + 2)).strokeBorder(Theme.background, lineWidth: 1.5).padding(1.5) }
                    .frame(width: frame.width + 7, height: frame.height + 7).offset(x: frame.minX - 3.5, y: frame.minY - 3.5)
                    .allowsHitTesting(false)
            }
            // The card alone fades in, and leaves at once: the pointer may be on what it covers. An outline that slides from block to block is always one step behind.
            ZStack(alignment: .topLeading) {
                if patience.isOpen, let aim = patience.aim, let frame = shelf.frame(of: aim), let column = shelf.column(aim) { card(column, aim.slice.map { column.bars[$0].slice }).modifier(Beside(place: frame, room: room)).id(aim).transition(.asymmetric(insertion: .opacity, removal: .identity)) }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: patience.isOpen)
        }
        .onContinuousHover { phase in if case .active(let point) = phase { move(to: shelf.aim(at: point)) } else { move(to: nil) } }
        .onTapGesture { point in if let aim = shelf.aim(at: point) { open(aim) } }
        .focusable().focused($isFocused).focusEffectDisabled()
        .onMoveCommand { direction in
            guard let arrow: Shelf.Arrow = [.left: .left, .right: .right, .up: .up, .down: .down][direction] else { return }
            move(to: shelf.next(from: patience.aim, arrow))
        }
        .onKeyPress(.return) { patience.aim.map { open($0); return .handled } ?? .ignored }
        .onKeyPress(.escape) { guard patience.isOpen else { return .ignored }; wait?.cancel(); patience.close(at: .now); return .handled }
        .onAppear { isFocused = true }
        .onDisappear { wait?.cancel() }
        // What it was on may have gone.
        .onChange(of: shelf.columns.map(\.id)) { move(to: nil) }
        .accessibilityHidden(true)
    }

    private func move(to aim: Aim?) {
        let isSame = aim == patience.aim
        let delay = patience.move(to: aim, at: .now)
        if delay != nil || !isSame { wait?.cancel() }
        guard let delay else { return }
        wait = Task { try? await Task.sleep(for: .seconds(delay)); if !Task.isCancelled { patience.open() } }
    }

    private func card(_ column: Shelf.Column, _ slice: Block.Slice?) -> HoverCard {
        let block = column.block, words = words(block)
        guard let slice else {
            return HoverCard(name: block.name, size: brief(block.bytes), about: block.about, marks: block.marks, facts: Block.State.allCases.compactMap { state in block.sizes[state].map { .init(state: state, text: "\(brief($0)) \(words.label(state))") } })
        }
        return HoverCard(name: block.parts.isEmpty ? block.name : slice.names.count > 3 ? slice.names.prefix(3).joined(separator: ", ") + " and \(slice.names.count - 3) more" : slice.names.formatted(.list(type: .and).locale(english)), size: brief(slice.bytes), about: slice.about, marks: slice.marks, facts: [.init(state: slice.state, text: "\(count(slice.count, slice.noun)) \(words.label(slice.state))")])
    }
}

// MARK: next to the cat

enum LastReading: Equatable { case never, going(String), done(Date) }

/// Where the page is, what it holds and what its colours mean.
struct BlocksHead<Controls: View>: View {
    let page: Page
    let root: Block?
    let eyebrow: String
    /// On the first page, in place of its name.
    var headline: String?
    /// One or two sentences.
    let summary: (Block) -> [String]
    let words: (Block?) -> BlockWords
    /// When it was read, or how far the reading is.
    let read: LastReading
    let again: () -> Void
    @ViewBuilder let controls: Controls
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let way = root?.way(model.trail) ?? [], block = way.last, title = way.count > 1 ? block!.name : headline ?? block?.name ?? page.rawValue, words = words(block)
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                // In a small window, only when it was read.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        if way.count > 1 { crumbs(way) } else { Text(eyebrow).foregroundStyle(Theme.secondary).fixedSize() }
                        if read != .never { Text("·").foregroundStyle(Theme.secondary).accessibilityHidden(true) }
                        ReadLine(read: read, again: again).fixedSize()
                    }
                    HStack(spacing: 6) { if way.count > 1 { crumbs(way) }; ReadLine(read: read, again: again) }
                }
                .font(.system(size: 12.5)).frame(height: BackButton.size).padding(.leading, model.behind(root) == nil ? 0 : BackButton.size + 8)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 26, weight: .semibold)).tracking(-0.5).lineLimit(1).truncationMode(.middle).accessibilityAddTraits(.isHeader)
                    // On two lines, one sentence each when they fit. Never three: they would touch the page.
                    let lines = block.map(summary) ?? [" "]
                    ViewThatFits(in: .horizontal) { Text(lines.joined(separator: " ")).fixedSize(); VStack(alignment: .leading, spacing: 1) { ForEach(lines, id: \.self) { Text($0).fixedSize() } }; Text(lines.joined(separator: " ")).lineLimit(2).minimumScaleFactor(0.8) }
                        .font(.system(size: 14)).foregroundStyle(Theme.secondary).monospacedDigit()
                        // Always two lines high: the title stays where it is when the words change.
                        .frame(height: 35, alignment: .topLeading)
                }
            }
            // One text after the other, never two at once.
            .id(title).transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.12)), removal: .opacity.animation(.easeOut(duration: 0.1))))
            .animation(reduceMotion ? nil : .default, value: title)
            // On top: it stays where it is while the words change.
            .overlay(alignment: .topLeading) { BackButton(root: root) }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 14) {
                controls
                HStack(spacing: 14) {
                    // The one that may be missing comes first: the others stay where they are.
                    ForEach([Block.State.unknown, .unused, .inUse].filter { words.names[$0] != nil && ($0 != .unknown || block?.counts[$0] != nil) }, id: \.self) { state in
                        HStack(spacing: 6) { Swatch(state: state); Text(words.names[state] ?? "").font(Theme.caption).foregroundStyle(Theme.secondary) }.accessibilityElement(children: .combine)
                    }
                }
            }
            .fixedSize()
        }
        .onChange(of: title) { AccessibilityNotification.Announcement(title).post() }
    }

    @ViewBuilder private func crumbs(_ way: [Block]) -> some View {
        let steps = root?.steps(model.trail) ?? []
        ForEach(steps, id: \.self) { step in
            Button(way[step.count].name) { model.open(step) }
                .buttonStyle(.plain).foregroundStyle(Theme.accent).lineLimit(1).help(step == steps.last ? "Go up (⌘↑)" : "")
            if step != steps.last { Text("›").foregroundStyle(Theme.secondary).accessibilityHidden(true) }
        }
    }
}

/// "Read 2 hours ago", and a way to read again.
private struct ReadLine: View {
    let read: LastReading
    let again: () -> Void
    var body: some View {
        switch read {
        case .never: EmptyView()
        case .going(let text):
            ProgressView().controlSize(.mini).scaleEffect(0.8).frame(width: 14, height: 14)
            Text(text).foregroundStyle(Theme.secondary).monospacedDigit().lineLimit(1)
        case .done(let date):
            TimelineView(.everyMinute) { _ in
                Button(action: again) {
                    HStack(spacing: 4) { ViewThatFits(in: .horizontal) { Text(ago(date)).fixedSize(); Color.clear.frame(width: 0, height: 0) }; IconView(.refresh) }.contentShape(.rect)
                }
                .buttonStyle(.plain).foregroundStyle(Theme.secondary).help("Read again").accessibilityLabel("\(ago(date)). Read again")
            }
        }
    }
}

/// "Read 2 hours ago".
func ago(_ date: Date, _ verb: String = "Read", now: Date = .now) -> String {
    let minutes = Int(now.timeIntervalSince(date) / 60)
    if minutes < 1 { return "\(verb) just now" }
    return "\(verb) \(minutes < 60 ? count(minutes, "minute") : minutes < 1440 ? count(minutes / 60, "hour") : count(minutes / 1440, "day")) ago"
}

/// "2h ago", where there is little room.
func briefAgo(_ date: Date, now: Date = .now) -> String {
    let minutes = Int(now.timeIntervalSince(date) / 60)
    if minutes < 1 { return "just now" }
    return minutes < 60 ? "\(minutes)m ago" : minutes < 1440 ? "\(minutes / 60)h ago" : "\(minutes / 1440)d ago"
}

/// One of a few ways to look at the same page.
struct Choice<Value: Hashable>: View {
    let options: [(value: Value, name: String)]
    @Binding var chosen: Value
    @Namespace private var places
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                Button { chosen = option.value } label: {
                    Text(option.name).font(Theme.label).foregroundStyle(option.value == chosen ? Theme.text : Theme.secondary).padding(.horizontal, 12).frame(height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain).matchedGeometryEffect(id: option.value, in: places).accessibilityAddTraits(option.value == chosen ? .isSelected : [])
            }
        }
        // One for all: it slides to the chosen one.
        .background { RoundedRectangle(cornerRadius: 7).fill(Theme.chosen).shadow(color: Theme.shadow.opacity(0.1), radius: 1, y: 1).matchedGeometryEffect(id: chosen, in: places, isSource: false) }
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.15), value: chosen)
        .padding(3).background(Theme.backdrop, in: .rect(cornerRadius: 9))
    }
}
