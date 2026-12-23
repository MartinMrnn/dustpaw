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
        let tile: Board.Tile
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
    @GestureState private var isPressed = false
    /// The last one touched stays above the others until it has landed.
    @State private var front: WidgetKind?
    @State private var refusals: [WidgetKind: Int] = [:]
    @FocusState private var focused: WidgetKind?
    /// Nothing is outlined until the keyboard is used, or a card is clicked.
    @State private var isOutlined = false

    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.8) }

    // MARK: geometry

    private static let gap = 12.0, menu = 208.0, preview = 87.0, caption = 28.0, shelfTop = 76.0
    /// The card's content box, the same as before the board: 20 on the sides and under, 4 on top, in a panel with an 8 pt margin.
    private var area: CGRect { CGRect(x: Self.menu + 20, y: 8 + heroHeight + 4, width: window.width - Self.menu - 48, height: window.height - heroHeight - 40) }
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
    /// Two previews in a row, smaller when there are many: the library does not scroll either.
    private func shelfScale(_ count: Int) -> Double {
        let rows = Double((count + 1) / 2), height = window.height - Self.shelfTop - 60
        return min(Self.preview / cell.width, (height / max(1, rows) - Self.caption) / cell.height)
    }
    private func shelfCenter(_ index: Int, _ scale: Double) -> CGPoint {
        CGPoint(x: 12 + Self.preview / 2 + Double(index % 2) * (Self.preview + 10), y: Self.shelfTop + cell.height * scale / 2 + Double(index / 2) * (cell.height * scale + Self.caption))
    }

    /// Where a widget is. When this changes, it flies there; when only the window changes, it just follows.
    private enum Spot: Equatable { case board(Board.Place), out(Board.Place), shelf(Int, of: Int), held, pulled }

    /// Only what is on screen is read, and the folders macOS asks about only for a widget on the board.
    private var isWhole: Bool { model.board.rank(of: .category) != nil }
    private var isWeighed: Bool { isWhole || model.isEditing || model.board.rank(of: .sources) != nil }

    // MARK: view

    var body: some View {
        // An Escape ends the drag before the button is up.
        let held = model.isDragging ? held : nil, pulled = model.isDragging ? pulled : nil
        let board = held?.board ?? pulled?.board ?? model.board, places = board.places, before = model.board.places
        let shelf = model.isEditing ? model.library.filter { $0 != held?.tile.widget } : [], scale = shelfScale(shelf.count)
        ZStack {
            Color.clear.contentShape(.rect).contextMenu { editButton }
                .frame(width: area.width, height: area.height).position(x: area.midX, y: area.midY)
            if let widget = held?.tile.widget ?? pulled?.widget, let place = places[widget] {
                RoundedRectangle(cornerRadius: 12).fill(Theme.selection).frame(width: size(place.size).width, height: cell.height)
                    .position(center(place)).animation(spring, value: place).transition(.opacity)
            }
            ForEach(Array(shelf.enumerated()), id: \.element) { index, widget in
                Text(widget.name).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8).frame(width: Self.preview + 6)
                    .position(x: shelfCenter(index, scale).x, y: shelfCenter(index, scale).y + cell.height * scale / 2 + 11)
                    .animation(spring, value: index).transition(.opacity).accessibilityHidden(true)
            }
            // In reading order, for the Tab key and VoiceOver.
            ForEach(model.board.tiles.map(\.widget) + (model.isEditing ? model.library : []), id: \.self) { widget in
                let spot: Spot = widget == held?.tile.widget ? .held : widget == pulled?.widget ? .pulled : places[widget].map { .board($0) } ?? before[widget].map { .out($0) } ?? .shelf(shelf.firstIndex(of: widget) ?? 0, of: shelf.count)
                tile(widget, spot, held, spot == .pulled ? places[widget] : before[widget], scale)
            }
        }
        .frame(width: window.width, height: window.height)
        .coordinateSpace(.named("board"))
        .animation(spring, value: model.isEditing)
        .animation(spring, value: held == nil && pulled == nil)
        .task(id: [isWeighed, isWhole]) {
            while isWeighed, !Task.isCancelled {
                await files.weigh(isWhole: isWhole)
                try? await Task.sleep(for: .seconds(3600))
            }
        }
        // Also when macOS takes the pointer away in the middle of a drag.
        .onChange(of: model.isEditing) { _, isEditing in
            isOutlined = false
            focused = isEditing ? model.board.tiles.first?.widget ?? model.library.first : nil
        }
        .onChange(of: isPressed) { _, isPressed in if !isPressed { self.held = nil; self.pulled = nil; model.isDragging = false } }
    }

    private func tile(_ widget: WidgetKind, _ spot: Spot, _ held: Held?, _ place: Board.Place?, _ shelfScale: Double) -> some View {
        let isHeld = spot == .held, isPulled = spot == .pulled, isOut = if case .out = spot { true } else { false }, isShelf = if case .shelf = spot { true } else { false }
        let places = isHeld ? held!.tile.size : isShelf ? 1 : place?.size ?? 1, size = size(places)
        let scale = isShelf ? shelfScale : isOut ? 0.9 : isHeld ? (held!.isOverBoard ? 1.03 : shelfScale * 1.15) : 1
        let center = switch spot { case .board(let place), .out(let place): center(place); case .shelf(let index, _): shelfCenter(index, shelfScale); case .held, .pulled: CGPoint.zero }
        let isPlaced = model.isEditing && !isHeld && !isPulled && !isShelf && !isOut
        let corner = isOnTheEdge(widget) ? Alignment.bottomLeading : .bottomTrailing
        return WidgetCard(widget: widget, isWide: places == 2)
            .animation(spring, value: places)
            .allowsHitTesting(!model.isEditing)
            .modifier(Stretch(hand: isPulled ? hand : nil, size: size))
            // Under the two buttons: over them, it would take the clicks past its rounded corner.
            .contentShape(.rect(cornerRadius: 12))
            .background { RoundedRectangle(cornerRadius: 12).fill(.white).shadow(color: Theme.text.opacity(0.22), radius: 18, y: 12).opacity(isHeld || isPulled ? 1 : 0) }
            .overlay { if focused == widget, isOutlined, model.isEditing, !isHeld { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent, lineWidth: 2 / scale) } }
            .overlay(alignment: corner) { if widget.sizes.count > 1 { grip(widget, corner, isPulled).opacity(isPlaced || isPulled ? 1 : 0).allowsHitTesting(isPlaced || isPulled) } }
            .overlay(alignment: .topTrailing) { minus(widget).scaleEffect(isPlaced ? 1 : 0.01).opacity(isPlaced ? 1 : 0).allowsHitTesting(isPlaced).offset(x: 8, y: -8) }
            .onTapGesture { if model.isEditing { if isShelf { add(widget) } else { focused = widget; isOutlined = true } } }
            .gesture(drag(widget, center, size, scale, isShelf), including: model.isEditing ? .all : .subviews)
            .contextMenu { menu(widget, places, isShelf) }
            .focusable(model.isEditing).focusEffectDisabled().focused($focused, equals: widget)
            .onKeyPress { key(widget, $0, isShelf) }
            .accessibilityElement(children: model.isEditing ? .ignore : .contain)
            .accessibilityLabel(isShelf || !model.isEditing ? widget.name : "\(widget.name), \((model.board.rank(of: widget) ?? 0) + 1) of \(model.board.tiles.count)")
            .accessibilityAddTraits(isShelf ? .isButton : [])
            .accessibilityAction { if model.isEditing { activate(widget, isShelf) } }
            .accessibilityActions { if !isShelf { actions(widget, places) } }
            .keyframeAnimator(initialValue: 0.0, trigger: refusals[widget] ?? 0) { $0.offset(x: $1) } keyframes: { _ in
                KeyframeTrack { for x in [-6.0, 5, -3, 0] { LinearKeyframe(reduceMotion ? 0 : x, duration: 0.07) } }
            }
            .scaleEffect(scale, anchor: isHeld ? held!.grip : .center)
            .opacity(isOut ? 0.35 : 1)
            .animation(spring, value: scale)
            .modifier(Follow(hand: isHeld || isPulled ? hand : nil, center: center))
            .animation(isHeld || isPulled ? nil : spring, value: spot)
            .zIndex(isHeld || isPulled ? 2 : front == widget ? 1 : 0)
            .transition(.opacity.combined(with: .offset(x: -16)))
    }

    private func minus(_ widget: WidgetKind) -> some View {
        Button { remove(widget) } label: {
            IconView(.minus).foregroundStyle(.white).frame(width: 22, height: 22).background(Mood.Level.critical.fill, in: .circle)
                .background { Circle().fill(.white).padding(-2).shadow(color: Theme.text.opacity(0.25), radius: 2, y: 1) }
        }
        .buttonStyle(.plain).focusable(false).help("Remove")
    }

    /// A small card in the last column is pulled by its left corner: on the right, the window ends.
    private func isOnTheEdge(_ widget: WidgetKind) -> Bool { model.board.places[widget].map { $0.size == 1 && $0.column == Board.columns - 1 } ?? false }

    /// The corner: a click changes the size, a pull shapes the card.
    private func grip(_ widget: WidgetKind, _ corner: Alignment, _ isPulled: Bool) -> some View {
        Path { $0.move(to: CGPoint(x: 18, y: 7)); $0.addQuadCurve(to: CGPoint(x: 7, y: 18), control: CGPoint(x: 18, y: 18)) }
            .stroke(isPulled ? Theme.accent : Color(hex: 0x8A94A0), style: StrokeStyle(lineWidth: 3, lineCap: .round))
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
        Button("Move earlier") { move(widget, model.board.moving(widget, by: -1)) }
        Button("Move later") { move(widget, model.board.moving(widget, by: 1)) }
        if widget.sizes.count > 1 { Button(size == 1 ? "Make medium" : "Make small") { resize(widget, to: 3 - size) } }
        Button("Remove") { remove(widget) }
    }

    // MARK: what the user does

    private func drag(_ widget: WidgetKind, _ center: CGPoint, _ size: CGSize, _ scale: Double, _ isShelf: Bool) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("board"))
            .updating($isPressed) { _, isPressed, _ in isPressed = true }
            .onChanged { value in
                if held == nil {
                    let grip = UnitPoint(x: 0.5 + (value.startLocation.x - center.x) / (size.width * scale), y: 0.5 + (value.startLocation.y - center.y) / (size.height * scale))
                    held = Held(tile: .init(widget: widget, size: isShelf ? 1 : model.board.tiles[model.board.rank(of: widget)!].size), grip: grip, board: model.board, isOverBoard: !isShelf)
                    model.isDragging = true
                    front = widget
                }
                guard model.isDragging, var now = held else { return }
                hand.center = CGPoint(x: value.location.x - (now.grip.x - 0.5) * size.width, y: value.location.y - (now.grip.y - 0.5) * size.height)
                now.isOverBoard = value.location.x > Self.menu
                (now.board, now.out) = now.isOverBoard ? model.board.dropping(now.tile, at: places(at: hand.center)) : (model.board.removing(widget), [])
                // Most moves change nothing else: only the card in the hand follows.
                if now != held { held = now }
            }
            .onEnded { _ in
                if model.isDragging, let held { arrange(held.board, "\(widget.name) \(held.isOverBoard ? "placed" : "removed")") }
                held = nil
                model.isDragging = false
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
        guard let new, let rank = new.rank(of: widget) else { return }
        front = widget
        arrange(new, "\(widget.name), \(rank + 1) of \(new.tiles.count)")
    }

    private func key(_ widget: WidgetKind, _ press: KeyPress, _ isShelf: Bool) -> KeyPress.Result {
        guard model.isEditing else { return .ignored }
        // The first key only shows where the keyboard is.
        guard isOutlined || press.key == .escape else { isOutlined = true; return .handled }
        switch press.key {
        // macOS keeps Tab for text fields unless its keyboard navigation is on. Past the last one, it goes on to the buttons.
        case .tab, "\u{19}":
            let all = model.board.tiles.map(\.widget) + model.library, next = (all.firstIndex(of: widget) ?? 0) + (press.modifiers.contains(.shift) ? -1 : 1)
            guard all.indices.contains(next) else { return .ignored }
            focused = all[next]
        case .return, .space:
            activate(widget, isShelf)
        case .leftArrow where !isShelf: move(widget, model.board.moving(widget, by: -1))
        case .rightArrow where !isShelf: move(widget, model.board.moving(widget, by: 1))
        case .upArrow where !isShelf: move(widget, model.board.moving(widget, rows: -1))
        case .downArrow where !isShelf: move(widget, model.board.moving(widget, rows: 1))
        case .delete where !isShelf, .deleteForward where !isShelf, "\u{7F}" where !isShelf:
            // The next one takes over, to remove several in a row.
            let rank = model.board.rank(of: widget) ?? 0
            remove(widget)
            focused = model.board.tiles.indices.contains(rank) ? model.board.tiles[rank].widget : model.board.tiles.last?.widget
        default: return .ignored
        }
        return .handled
    }
}

/// Where the held card is, and how wide the pulled one is. Apart from the rest, so that a move of the pointer draws a single card again.
@Observable private final class Hand { var center = CGPoint.zero; var width = 0.0 }

private struct Follow: ViewModifier {
    let hand: Hand?
    let center: CGPoint
    func body(content: Content) -> some View { content.position(hand?.center ?? center) }
}

private struct Stretch: ViewModifier {
    let hand: Hand?
    let size: CGSize
    func body(content: Content) -> some View { content.frame(width: hand?.width ?? size.width, height: size.height) }
}

/// What takes the menu's place while the board is edited. The previews are the widgets themselves, in the layer above.
struct LibraryView: View {
    @Environment(Model.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Widgets").font(Theme.label.weight(.semibold)).padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if !model.isStandard { Button("Restore default") { model.restoreBoard() }.buttonStyle(ActionButtonStyle()).transition(.opacity) }
        }
        .padding(.top, 46).padding(.horizontal, 12).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
