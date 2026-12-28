import SwiftUI

/// The Overview's widgets, on the board and in the library. They all live in this one layer over the window:
/// going from one side to the other is a change of position and scale, never a copy.
struct BoardView: View {
    let window: CGSize
    let heroHeight: CGFloat
    @Environment(Model.self) private var model
    @Environment(FilesModel.self) private var files
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the pointer holds.
    private struct Held: Equatable {
        let widget: WidgetKind, size: Int
        /// Where the card was taken: it stays under the pointer while the card grows.
        let grip: UnitPoint
        /// The board if it is dropped now, without the widgets that give way.
        var board: Board
        var out: [WidgetKind] = []
        var isOverBoard: Bool
    }
    @State private var held: Held?
    /// A card pulled by its corner.
    private struct Pulled: Equatable {
        let widget: WidgetKind
        /// The board in each size, nil when it is full.
        let small: Board?, medium: Board?
        /// The board if the button is released now.
        var board: Board
    }
    @State private var pulled: Pulled?
    @State private var hand = Hand()
    @State private var scroll = Scroll()
    /// The wheel moves the library at once, a reveal in one go with the widget that lands there.
    @State private var reveals = 0
    @GestureState private var isPressed = false
    /// The last one touched stays above the others until it has landed.
    @State private var front: WidgetKind?
    @State private var refusals: [WidgetKind: Int] = [:]
    @FocusState private var focused: WidgetKind?
    /// Nothing is outlined until the keyboard is used, or a card is clicked.
    @State private var isOutlined = false

    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.8) }

    // MARK: geometry

    private static let gap = 12.0, menu = 208.0, preview = 87.0
    /// The card's content box, the same as before the board: 20 on the sides and under, 4 on top, in a panel with an 8 pt margin.
    private var area: CGRect { CGRect(x: Self.menu + 20, y: 8 + heroHeight + 4, width: Double(window.width) - Self.menu - 48, height: window.height - heroHeight - 40) }
    private var cell: CGSize {
        CGSize(width: (area.width - Self.gap * Double(Board.columns - 1)) / Double(Board.columns), height: (area.height - Self.gap * Double(Board.rows - 1)) / Double(Board.rows))
    }
    private func size(_ places: Int) -> CGSize { CGSize(width: cell.width * Double(places) + Self.gap * Double(places - 1), height: cell.height) }
    private func center(_ place: Board.Place) -> CGPoint {
        CGPoint(x: area.minX - Self.gap / 2 + place.center.x * (cell.width + Self.gap), y: area.minY - Self.gap / 2 + place.center.y * (cell.height + Self.gap))
    }
    private func places(at point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - area.minX + Self.gap / 2) / (cell.width + Self.gap), y: (point.y - area.minY + Self.gap / 2) / (cell.height + Self.gap))
    }

    /// Where a preview is in the library, whatever the size of the window: two in a row, under the titles of their groups.
    private struct Slot: Equatable { var column = 0, row = 0, titles = 0 }
    /// Under the window's buttons, and over "Restore default".
    private static let shelfTop = 46.0, shelfBottom = 72.0, caption = 24.0, title = 26.0
    private var shelfScale: Double { Self.preview / cell.width }
    private var shelfRow: Double { cell.height * shelfScale + Self.caption }
    private func slots(_ shelf: [WidgetKind]) -> (all: [WidgetKind: Slot], end: Slot) {
        var all: [WidgetKind: Slot] = [:], end = Slot()
        for group in WidgetGroup.allCases {
            let widgets = shelf.filter { $0.group == group }
            guard !widgets.isEmpty else { continue }
            end.titles += 1
            for (index, widget) in widgets.enumerated() { all[widget] = Slot(column: index % 2, row: end.row + index / 2, titles: end.titles) }
            end.row += (widgets.count + 1) / 2
        }
        return (all, end)
    }
    /// The top of a slot, before the library is scrolled.
    private func top(_ slot: Slot) -> Double { Self.shelfTop + Double(slot.titles) * Self.title + Double(max(0, slot.titles - 1)) * 14 + Double(slot.row) * shelfRow }
    private func center(_ slot: Slot) -> CGPoint { CGPoint(x: 12 + Self.preview / 2 + Double(slot.column) * (Self.preview + 10), y: top(slot) + cell.height * shelfScale / 2) }
    /// How far the library scrolls: not at all when everything fits.
    private func overflow(_ end: Slot) -> Double { max(0, top(end) - (window.height - Self.shelfBottom)) }

    /// Where a widget is. When this changes, it flies there; when only the window changes, it just follows.
    private enum Spot: Equatable { case board(Board.Place), out(Board.Place), shelf(Slot, end: Slot), held, pulled }

    /// Only what is on screen is read, and the home folder only for a widget on the board, once allowed.
    private var isWhole: Bool { model.board.places[.category] != nil && files.isAllowed }
    private var isWeighed: Bool { model.isEditing || model.board.places[.category] != nil || model.board.places[.sources] != nil }

    // MARK: view

    var body: some View {
        // An Escape ends the drag before the button is up.
        let held = model.isDragging ? held : nil, pulled = model.isDragging ? pulled : nil
        let board = held?.board ?? pulled?.board ?? model.board, places = board.places, before = model.board.places
        let (shelf, end) = slots(model.isEditing ? model.library.filter { $0 != held?.widget } : []), overflow = overflow(end)
        ZStack {
            Color.clear.contentShape(.rect).contextMenu { editButton }
                .frame(width: area.width, height: area.height).position(x: area.midX, y: area.midY)
            if let widget = held?.widget ?? pulled?.widget, let place = places[widget] {
                RoundedRectangle(cornerRadius: 12).fill(Theme.selection).frame(width: size(place.size).width, height: cell.height)
                    .position(center(place)).animation(spring, value: place).transition(.opacity)
            }
            ForEach(WidgetGroup.allCases.filter { group in shelf.keys.contains { $0.group == group } }, id: \.self) { group in
                let slot = shelf.filter { $0.key.group == group }.values.min { $0.row < $1.row }!
                HStack(spacing: 7) {
                    IconView(group.icon).foregroundStyle(Theme.secondary)
                    Text(group.rawValue).font(Theme.label.weight(.semibold))
                }
                .frame(width: Self.menu - 26, height: 16, alignment: .leading).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                .modifier(Follow(hand: nil, center: CGPoint(x: Self.menu / 2, y: top(slot) - Self.title + 8), scroll: scroll, overflow: overflow))
                .animation(spring, value: [slot, end]).transition(.opacity)
            }
            ForEach(shelf.keys.sorted { $0.rawValue < $1.rawValue }, id: \.self) { widget in
                let slot = shelf[widget]!
                Text(widget.name).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8).frame(width: Self.preview + 6)
                    .modifier(Follow(hand: nil, center: CGPoint(x: center(slot).x, y: top(slot) + cell.height * shelfScale + 11), scroll: scroll, overflow: overflow))
                    .animation(spring, value: [slot, end]).transition(.opacity).accessibilityHidden(true)
            }
            // In reading order, for the Tab key and VoiceOver.
            ForEach(model.board.widgets + (model.isEditing ? model.library : []), id: \.self) { widget in
                let spot: Spot = widget == held?.widget ? .held : widget == pulled?.widget ? .pulled : places[widget].map { .board($0) } ?? before[widget].map { .out($0) } ?? .shelf(shelf[widget] ?? Slot(), end: end)
                tile(widget, spot, held, spot == .pulled ? places[widget] : before[widget], overflow)
            }
            if model.isEditing {
                LibraryEdges(scroll: scroll, overflow: overflow) { front = nil } foot: {
                    if !model.isStandard { Button("Restore default") { model.restoreBoard() }.buttonStyle(ActionButtonStyle()).padding(12).transition(.opacity) }
                }
                .frame(width: Self.menu).frame(maxWidth: .infinity, alignment: .leading).zIndex(0.5).transition(.opacity)
            }
        }
        .frame(width: window.width, height: window.height)
        .coordinateSpace(.named("board"))
        .animation(spring, value: model.isEditing)
        .animation(spring, value: held == nil && pulled == nil)
        .animation(spring, value: model.isStandard)
        .animation(spring, value: reveals)
        .task(id: [isWeighed, isWhole]) {
            while isWeighed, !Task.isCancelled {
                await files.weigh(isWhole: isWhole)
                try? await Task.sleep(for: .seconds(3600))
            }
        }
        // Also when macOS takes the pointer away in the middle of a drag.
        .onChange(of: model.isEditing) { _, isEditing in
            isOutlined = false
            focused = isEditing ? model.board.widgets.first ?? model.library.first : nil
            scroll.offset = 0
        }
        .onChange(of: focused) { _, focused in if let focused, isOutlined { reveal(focused) } }
        .onChange(of: isPressed) { _, isPressed in if !isPressed { self.held = nil; self.pulled = nil; model.isDragging = false } }
    }

    private func tile(_ widget: WidgetKind, _ spot: Spot, _ held: Held?, _ place: Board.Place?, _ overflow: Double) -> some View {
        let isHeld = spot == .held, isPulled = spot == .pulled, isOut = if case .out = spot { true } else { false }, isShelf = if case .shelf = spot { true } else { false }
        let places = isHeld ? held!.size : isShelf ? 1 : place?.size ?? 1, size = size(places)
        let scale = isShelf ? shelfScale : isOut ? 0.9 : isHeld ? (held!.isOverBoard ? 1.03 : shelfScale * 1.15) : 1
        let center = switch spot { case .board(let place), .out(let place): self.center(place); case .shelf(let slot, _): self.center(slot); case .held, .pulled: CGPoint.zero }
        let isPlaced = model.isEditing && !isHeld && !isPulled && !isShelf && !isOut
        let corner = isOnTheEdge(widget) ? Alignment.bottomLeading : .bottomTrailing
        return WidgetCard(widget: widget, isWide: places == 2)
            .animation(spring, value: places)
            .allowsHitTesting(!model.isEditing)
            .modifier(Stretch(hand: isPulled ? hand : nil, size: size))
            // Under the two buttons: over them, it would take the clicks past its rounded corner.
            .contentShape(.rect(cornerRadius: 12))
            .background { RoundedRectangle(cornerRadius: 12).fill(Theme.raised).shadow(color: Theme.shadow.opacity(0.22), radius: 18, y: 12).opacity(isHeld || isPulled ? 1 : 0) }
            .overlay { if focused == widget, isOutlined, model.isEditing, !isHeld { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent, lineWidth: 2 / scale) } }
            .overlay(alignment: corner) { if widget.sizes.count > 1 { grip(widget, corner, isPulled).opacity(isPlaced || isPulled ? 1 : 0).allowsHitTesting(isPlaced || isPulled) } }
            .overlay(alignment: .topTrailing) { MinusButton { remove(widget) }.scaleEffect(isPlaced ? 1 : 0.01).opacity(isPlaced ? 1 : 0).allowsHitTesting(isPlaced).offset(x: 8, y: -8) }
            .onTapGesture { if model.isEditing { if isShelf { add(widget) } else { focused = widget; isOutlined = true } } }
            .gesture(drag(widget, center, size, scale, isShelf, overflow), including: model.isEditing ? .all : .subviews)
            .contextMenu { menu(widget, places, isShelf) }
            .focusable(model.isEditing).focusEffectDisabled().focused($focused, equals: widget)
            .onKeyPress { key(widget, $0, isShelf) }
            .accessibilityElement(children: model.isEditing ? .ignore : .contain)
            .accessibilityLabel(isShelf || !model.isEditing ? widget.name : spoken(widget, model.board))
            .accessibilityAddTraits(isShelf ? .isButton : [])
            .accessibilityAction { if model.isEditing { activate(widget, isShelf) } }
            .accessibilityActions { if !isShelf { actions(widget, places) } }
            .keyframeAnimator(initialValue: 0.0, trigger: refusals[widget] ?? 0) { $0.offset(x: $1) } keyframes: { _ in
                KeyframeTrack { for x in [-6.0, 5, -3, 0] { LinearKeyframe(reduceMotion ? 0 : x, duration: 0.07) } }
            }
            .scaleEffect(scale, anchor: isHeld ? held!.grip : .center)
            .opacity(isOut ? 0.35 : 1)
            .animation(spring, value: scale)
            .modifier(Follow(hand: isHeld || isPulled ? hand : nil, center: center, scroll: isShelf ? scroll : nil, overflow: overflow))
            .animation(isHeld || isPulled ? nil : spring, value: spot)
            .zIndex(isHeld || isPulled ? 2 : front == widget ? 1 : 0)
            .transition(.opacity.combined(with: .offset(x: -16)))
    }

    /// A small card in the last column is pulled by its left corner: on the right, the window ends.
    private func isOnTheEdge(_ widget: WidgetKind) -> Bool { model.board.places[widget].map { $0.size == 1 && $0.column == Board.columns - 1 } ?? false }

    /// The corner: a click changes the size, a pull shapes the card.
    private func grip(_ widget: WidgetKind, _ corner: Alignment, _ isPulled: Bool) -> some View {
        Path { $0.move(to: CGPoint(x: 18, y: 7)); $0.addQuadCurve(to: CGPoint(x: 7, y: 18), control: CGPoint(x: 18, y: 18)) }
            .stroke(isPulled ? Theme.accent : Mood.Level.asleep.fill, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .frame(width: 24, height: 24).scaleEffect(x: corner == .bottomLeading ? -1 : 1).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("board"))
                .updating($isPressed) { _, isPressed, _ in isPressed = true }
                .onChanged { pull(widget, $0.translation) }
                .onEnded { _ in release(widget) })
            .help("Change size")
    }

    @ViewBuilder private func menu(_ widget: WidgetKind, _ size: Int, _ isShelf: Bool) -> some View {
        if isShelf {
            Button("Add") { add(widget) }
        } else {
            if widget.sizes.count > 1 {
                Picker("Size", selection: Binding { size } set: { resize(widget, to: $0) }) { Text("Small").tag(1); Text("Medium").tag(2) }.pickerStyle(.inline).labelsHidden()
            }
            Button("Remove") { remove(widget) }
        }
        Divider()
        editButton
    }
    @ViewBuilder private var editButton: some View { Button(model.isEditing ? "Done" : "Edit widgets") { model.toggleEditing() } }

    @ViewBuilder private func actions(_ widget: WidgetKind, _ size: Int) -> some View {
        Button("Move left") { move(widget, model.board.moving(widget, columns: -1)) }
        Button("Move right") { move(widget, model.board.moving(widget, columns: 1)) }
        Button("Move up") { move(widget, model.board.moving(widget, rows: -1)) }
        Button("Move down") { move(widget, model.board.moving(widget, rows: 1)) }
        if widget.sizes.count > 1 { Button(size == 1 ? "Make medium" : "Make small") { resize(widget, to: 3 - size) } }
        Button("Remove") { remove(widget) }
    }

    // MARK: what the user does

    private func drag(_ widget: WidgetKind, _ center: CGPoint, _ size: CGSize, _ scale: Double, _ isShelf: Bool, _ overflow: Double) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("board"))
            .updating($isPressed) { _, isPressed, _ in isPressed = true }
            .onChanged { value in
                if held == nil {
                    let y = center.y - (isShelf ? min(scroll.offset, overflow) : 0)
                    let grip = UnitPoint(x: 0.5 + (value.startLocation.x - center.x) / (size.width * scale), y: 0.5 + (value.startLocation.y - y) / (size.height * scale))
                    held = Held(widget: widget, size: model.board.places[widget]?.size ?? 1, grip: grip, board: model.board, isOverBoard: !isShelf)
                    model.isDragging = true
                    front = widget
                }
                guard model.isDragging, var now = held else { return }
                hand.center = CGPoint(x: value.location.x - (now.grip.x - 0.5) * size.width, y: value.location.y - (now.grip.y - 0.5) * size.height)
                now.isOverBoard = value.location.x > Self.menu
                (now.board, now.out) = now.isOverBoard ? model.board.dropping(widget, size: now.size, at: places(at: hand.center)) : (model.board.removing(widget), [])
                // Most moves change nothing else: only the card in the hand follows.
                if now != held { held = now }
            }
            .onEnded { _ in
                let dropped = model.isDragging ? held : nil
                if let dropped { arrange(dropped.board, dropped.isOverBoard ? spoken(widget, dropped.board) : "\(widget.name) removed") }
                held = nil
                model.isDragging = false
                if let gone = dropped?.isOverBoard == false ? widget : dropped?.out.last { reveal(gone) }
            }
    }

    private func pull(_ widget: WidgetKind, _ translation: CGSize) {
        guard let place = model.board.places[widget] else { return }
        if pulled == nil {
            guard hypot(translation.width, translation.height) >= 4 else { return }
            pulled = Pulled(widget: widget, small: place.size == 1 ? model.board : model.board.resizing(widget, to: 1), medium: place.size == 2 ? model.board : model.board.resizing(widget, to: 2), board: model.board)
            model.isDragging = true
            front = widget
        }
        guard model.isDragging, var now = pulled else { return }
        let isLeft = isOnTheEdge(widget), start = size(place.size).width, side = center(place).x + (isLeft ? start : -start) / 2
        let (width, size) = Board.stretch(to: start + (isLeft ? -1 : 1) * translation.width, small: size(1).width, medium: size(2).width, canGrow: now.medium != nil)
        hand.width = width
        // The other side stays where it is.
        hand.center = CGPoint(x: side + (isLeft ? -width : width) / 2, y: center(place).y)
        now.board = (size == 2 ? now.medium : now.small) ?? model.board
        if now != pulled { pulled = now }
    }
    private func release(_ widget: WidgetKind) {
        if let now = pulled {
            if model.isDragging {
                if now.board != model.board { arrange(now.board, "\(widget.name) \(now.board == now.medium ? "medium" : "small")") }
                else if now.medium == nil, hand.width > size(1).width { refuse(widget, "The board is full") }
            }
        } else if let size = model.board.places[widget]?.size { resize(widget, to: 3 - size) }
        pulled = nil
        model.isDragging = false
    }

    private func arrange(_ board: Board, _ message: String) {
        // Putting it there is asking for it.
        if model.board.places[.category] == nil, board.places[.category] != nil { files.read() }
        model.arrange(board)
        AccessibilityNotification.Announcement(message).post()
    }
    private func refuse(_ widget: WidgetKind, _ message: String) {
        refusals[widget, default: 0] += 1
        AccessibilityNotification.Announcement(message).post()
    }
    private func add(_ widget: WidgetKind) {
        guard let new = model.board.adding(widget) else { return refuse(widget, "The board is full") }
        front = widget
        arrange(new, "\(widget.name) added")
    }
    private func remove(_ widget: WidgetKind) {
        front = widget
        arrange(model.board.removing(widget), "\(widget.name) removed")
        reveal(widget)
    }
    private func resize(_ widget: WidgetKind, to size: Int) {
        guard let new = model.board.resizing(widget, to: size) else { return model.board.places[widget]?.size == size ? () : refuse(widget, "The board is full") }
        front = widget
        arrange(new, "\(widget.name) \(size == 2 ? "medium" : "small")")
    }
    /// Return, or a press with VoiceOver.
    private func activate(_ widget: WidgetKind, _ isShelf: Bool) {
        if isShelf { add(widget) } else if let size = model.board.places[widget]?.size, widget.sizes.count > 1 { resize(widget, to: 3 - size) }
    }
    private func move(_ widget: WidgetKind, _ new: Board?) {
        guard let new else { return }
        front = widget
        arrange(new, spoken(widget, new))
    }
    private func spoken(_ widget: WidgetKind, _ board: Board) -> String { board.places[widget].map { "\(widget.name), row \($0.row + 1), column \($0.column + 1)" } ?? widget.name }
    /// Scrolls the library to a widget that just went there, or that the keyboard reached.
    private func reveal(_ widget: WidgetKind) {
        let (shelf, end) = slots(model.library)
        guard let slot = shelf[widget], model.isEditing else { return }
        let offset = min(scroll.offset, overflow(end)), top = top(slot) - offset
        scroll.offset = offset + min(0, top - Self.title - Self.shelfTop) + max(0, top + shelfRow - (window.height - Self.shelfBottom))
        reveals += 1
    }

    private func key(_ widget: WidgetKind, _ press: KeyPress, _ isShelf: Bool) -> KeyPress.Result {
        guard model.isEditing else { return .ignored }
        // The first key only shows where the keyboard is.
        guard isOutlined || press.key == .escape else { isOutlined = true; return .handled }
        switch press.key {
        // macOS keeps Tab for text fields unless its keyboard navigation is on. Past the last one, it goes on to the buttons.
        case .tab, "\u{19}":
            let all = model.board.widgets + model.library, next = (all.firstIndex(of: widget) ?? 0) + (press.modifiers.contains(.shift) ? -1 : 1)
            guard all.indices.contains(next) else { return .ignored }
            focused = all[next]
        case .return, .space:
            activate(widget, isShelf)
        case .leftArrow where !isShelf: move(widget, model.board.moving(widget, columns: -1))
        case .rightArrow where !isShelf: move(widget, model.board.moving(widget, columns: 1))
        case .upArrow where !isShelf: move(widget, model.board.moving(widget, rows: -1))
        case .downArrow where !isShelf: move(widget, model.board.moving(widget, rows: 1))
        case .delete where !isShelf, .deleteForward where !isShelf, "\u{7F}" where !isShelf:
            // The next one takes over, to remove several in a row.
            let rank = model.board.widgets.firstIndex(of: widget) ?? 0
            remove(widget)
            let left = model.board.widgets
            focused = left.indices.contains(rank) ? left[rank] : left.last
        default: return .ignored
        }
        return .handled
    }
}

/// Where the held card is, and how wide the pulled one is. Apart from the rest, so that a move of the pointer draws a single card again.
@Observable final class Hand { var center = CGPoint.zero; var width = 0.0 }

/// How far the library is scrolled. Apart too: only the positions change.
@Observable final class Scroll { var offset = 0.0 }

struct Follow: ViewModifier {
    let hand: Hand?
    let center: CGPoint
    var scroll: Scroll?
    var overflow = 0.0
    func body(content: Content) -> some View { content.position(hand?.center ?? CGPoint(x: center.x, y: center.y - min(scroll?.offset ?? 0, overflow))) }
}

private struct Stretch: ViewModifier {
    let hand: Hand?
    let size: CGSize
    func body(content: Content) -> some View { content.frame(width: hand?.width ?? size.width, height: size.height) }
}

/// On the corner of a widget that can go.
struct MinusButton: View {
    let act: () -> Void
    var body: some View {
        Button(action: act) {
            IconView(.minus).foregroundStyle(.white).frame(width: 22, height: 22).background(Mood.Level.critical.fill, in: .circle)
                .background { Circle().fill(Theme.background).padding(-2).shadow(color: Theme.shadow.opacity(0.25), radius: 2, y: 1) }
        }
        .buttonStyle(.plain).focusable(false).help("Remove")
    }
}

/// What the previews fade under when the library scrolls: the window's buttons, and what is at its foot.
struct LibraryEdges<Foot: View>: View {
    let scroll: Scroll
    let overflow: Double
    var color = Theme.backdrop, top = 44.0
    let onScroll: () -> Void
    @ViewBuilder let foot: Foot
    var body: some View {
        VStack(spacing: 0) {
            edge(.top).frame(height: top)
            Wheel { delta in
                scroll.offset = max(0, min(overflow, min(scroll.offset, overflow) - delta))
                onScroll()
            }
            edge(.bottom).frame(height: 72).overlay(alignment: .bottom) { foot }
        }
    }
    private func edge(_ side: Edge.Set) -> some View {
        VStack(spacing: 0) {
            let fade = LinearGradient(colors: [color, color.opacity(0)], startPoint: side == .top ? .top : .bottom, endPoint: side == .top ? .bottom : .top).frame(height: 12)
            if side == .bottom { fade }
            color
            if side == .top { fade }
        }
    }
}

/// Only takes the scroll wheel: clicks and drags go through, to the previews under it.
/// shortcut: stops dead at both ends and shows no scroll bar, an NSScrollView the day somebody misses them.
private struct Wheel: NSViewRepresentable {
    let onScroll: (Double) -> Void
    final class Pane: NSView {
        var onScroll: ((Double) -> Void)?
        override func hitTest(_ point: NSPoint) -> NSView? { NSApp.currentEvent?.type == .scrollWheel ? super.hitTest(point) : nil }
        // A mouse wheel counts in lines, a trackpad in points.
        override func scrollWheel(with event: NSEvent) { onScroll?(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 16)) }
    }
    func makeNSView(context: Context) -> Pane { Pane() }
    func updateNSView(_ pane: Pane, context: Context) { pane.onScroll = onScroll }
}

private extension WidgetGroup {
    var icon: Icon {
        switch self {
        case .performance: .gaugeCard
        case .storage: .database
        case .connections: .cable
        case .mac: .laptop
        }
    }
}
