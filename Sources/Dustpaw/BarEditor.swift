import SwiftUI

/// Over the page: chooses what the menu bar shows, with the figures of this Mac. Saved at once, and seen at the next opening of the panel.
struct BarEditor: View {
    @Binding var isOpen: Bool
    @Environment(SpeedTest.self) private var test
    @State private var bar = Bar.load(from: .standard)
    /// nil for the few milliseconds of the first reading.
    @State private var figures: BarFigures?

    var body: some View {
        ZStack {
            Theme.background
            if let figures { BarStage(bar: $bar, figures: figures) { isOpen = false } }
        }
        .clipShape(.rect(cornerRadius: 10))
        .onChange(of: bar) { bar.save(in: .standard) }
        .task {
            let all = Set(BarWidget.allCases)
            var (vitals, counts) = await Vitals.read(for: all, since: nil)
            figures = BarFigures(vitals: vitals, speed: test.face)
            let devices = await Vitals.devices()
            figures?.vitals.devices = devices
            while (try? await Task.sleep(for: .seconds(2))) != nil {
                (vitals, counts) = await Vitals.read(for: all, since: counts)
                vitals.devices = devices
                figures = BarFigures(vitals: vitals, speed: test.face)
            }
        }
    }
}

/// Where everything is, for one size of the page.
struct BarLayout {
    let size: CGSize
    /// Of the widgets. The panel is drawn smaller when it would not fit, and always whole.
    let tallest: Double

    static let menuBar = 28.0, left = 32.0, card = 141.0, top = 154.0, foot = 72.0, title = 28.0
    var scale: Double { min(1, (Double(size.height) - Self.menuBar - 28) / (tallest + Bar.around)) }
    /// The panel hangs from the menu bar, on the right.
    var right: Double { Double(size.width) - (size.width < 800 ? 24 : 44) }
    var panelTop: Double { Self.menuBar + 8 }
    var panelLeft: Double { right - BarView.width * scale }
    /// Next to a card of the library.
    var words: CGRect { CGRect(x: Self.left + Self.card + 16, y: 0, width: min(236, panelLeft - 28 - Self.left - Self.card - 16), height: 0) }

    func center(_ frame: CGRect) -> CGPoint { CGPoint(x: panelLeft + (14 + Double(frame.midX)) * scale, y: panelTop + (14 + Double(frame.midY)) * scale) }
    /// From the page to the widgets of the panel.
    func inPanel(_ point: CGPoint) -> CGPoint { CGPoint(x: (Double(point.x) - panelLeft) / scale - 14, y: (Double(point.y) - panelTop) / scale - 14) }

    /// The dial has no edge of its own: out of the panel, it gets a card.
    static func margin(_ widget: BarWidget) -> Double { widget.shape == .dial ? 14 : 0 }
    /// In the library, everything is as wide as a tile.
    static func shelfScale(_ widget: BarWidget) -> Double { card / (Double(widget.size.width) + 2 * margin(widget)) }
    static func shelfHeight(_ widget: BarWidget) -> Double { (Double(widget.size.height) + 2 * margin(widget)) * shelfScale(widget) }
    /// A button has less to show than to say.
    static func row(_ widget: BarWidget) -> Double { max(66, shelfHeight(widget) + 14) }
    /// The top of each row, under the titles of the two groups, before the library is scrolled.
    static func shelf(_ widgets: [BarWidget]) -> (tops: [BarWidget: Double], titles: [Bool: Double], end: Double) {
        var tops: [BarWidget: Double] = [:], titles: [Bool: Double] = [:], end = top
        for isTool in [false, true] {
            let group = widgets.filter { $0.isTool == isTool }
            if group.isEmpty { continue }
            if end > top { end += 16 }
            titles[isTool] = end
            end += title
            for widget in group { tops[widget] = end; end += row(widget) }
        }
        return (tops, titles, end)
    }
    /// How far the library scrolls: not at all when everything fits.
    func overflow(_ end: Double) -> Double { max(0, end - (Double(size.height) - Self.foot)) }
}

/// The library, and the panel under a drawn menu bar. As on the Overview, the widgets all live in one layer: they never are copies.
struct BarStage: View {
    @Binding var bar: Bar
    let figures: BarFigures, close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the pointer holds.
    private struct Held: Equatable {
        let widget: BarWidget
        /// Where the card was taken: it stays under the pointer while it grows.
        let grip: UnitPoint
        let isNew: Bool
        /// The panel if it is dropped now.
        var bar: Bar
        var isOverPanel: Bool
    }
    @State private var held: Held?
    /// Escape ends it before the button is up.
    @State private var isDragging = false
    @State private var hand = Hand()
    @State private var scroll = Scroll()
    @State private var reveals = 0
    @GestureState private var isPressed = false
    /// The last one touched stays above the others until it has landed.
    @State private var front: BarWidget?
    @FocusState private var focused: BarWidget?
    /// Nothing is outlined until the keyboard is used, or a card is clicked.
    @State private var isOutlined = false

    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.8) }
    /// A Mac without a battery has nothing to choose there. A mouse can come back.
    private func isHidden(_ widget: BarWidget) -> Bool { widget == .battery && !figures.vitals.canShow(widget) }
    private var shown: Bar { bar.only { !isHidden($0) } }
    private var library: [BarWidget] { library(of: shown) }
    private func library(of bar: Bar) -> [BarWidget] { BarWidget.allCases.filter { !bar.widgets.contains($0) && !isHidden($0) } }

    private enum Spot: Equatable { case panel(CGRect, scale: Double), shelf(Double, end: Double), held }

    var body: some View {
        GeometryReader { geo in
            let held = isDragging ? held : nil, bar = held?.bar ?? shown, frames = bar.frames
            let layout = BarLayout(size: geo.size, tallest: held.map { shown.tallest(with: $0.widget) } ?? bar.height)
            let library = library.filter { $0 != held?.widget || held?.isNew == true }, shelf = BarLayout.shelf(library), overflow = layout.overflow(shelf.end)
            ZStack(alignment: .topLeading) {
                // Over the edges of the library, that would cut its shadow.
                panel(bar, layout).zIndex(0.6)
                if let widget = held?.widget, let frame = frames[widget] {
                    RoundedRectangle(cornerRadius: 12).fill(Theme.selection).frame(width: frame.width, height: frame.height).scaleEffect(layout.scale)
                        .position(layout.center(frame)).animation(spring, value: frame).zIndex(0.7).transition(.opacity)
                }
                ForEach(shelf.titles.keys.sorted { !$0 && $1 }, id: \.self) { isTool in
                    HStack(spacing: 7) { IconView(isTool ? .sparklesSolid : .gaugeCard).foregroundStyle(Theme.secondary); Text(isTool ? "To use" : "To look at").font(Theme.label.weight(.semibold)) }
                        .frame(width: 200, height: 16, alignment: .leading).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                        .modifier(Follow(hand: nil, center: CGPoint(x: BarLayout.left + 100, y: shelf.titles[isTool]! + 8), scroll: scroll, overflow: overflow))
                        .animation(spring, value: [shelf.titles[isTool]!, shelf.end]).transition(.opacity)
                }
                ForEach(library, id: \.self) { widget in
                    words(widget, isTaken: held?.widget == widget, top: shelf.tops[widget]!, layout, overflow).animation(spring, value: [shelf.tops[widget]!, shelf.end]).transition(.opacity)
                }
                // In reading order, for the Tab key and VoiceOver.
                ForEach(shown.widgets + self.library, id: \.self) { widget in
                    let spot: Spot = widget == held?.widget ? .held : frames[widget].map { .panel($0, scale: layout.scale) } ?? .shelf(shelf.tops[widget] ?? 0, end: shelf.end)
                    card(widget, spot, held, layout, overflow)
                }
                LibraryEdges(scroll: scroll, overflow: overflow, color: Theme.background, top: BarLayout.top - 8) { front = nil } foot: { foot }
                    .frame(width: layout.panelLeft - 12).zIndex(0.5)
                heading(layout, isEmpty: library.isEmpty).zIndex(0.5)
            }
            .animation(spring, value: held == nil)
            .animation(spring, value: self.bar)
            .animation(spring, value: reveals)
            .onChange(of: focused) { _, focused in if let focused, isOutlined { reveal(focused, shown, layout) } }
            .onChange(of: isPressed) { _, isPressed in if !isPressed { self.held = nil; isDragging = false } }
        }
        .coordinateSpace(.named("bar"))
        .onAppear { focused = shown.widgets.first ?? library.first }
        .accessibilityElement(children: .contain).accessibilityLabel("Menu bar")
    }

    // MARK: what does not move

    private func heading(_ layout: BarLayout, isEmpty: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            Theme.track.frame(height: BarLayout.menuBar)
            HStack(spacing: 14) { IconView(.wifi); IconView(.batteryMedium); Text("Mon 9:41").font(Theme.label) }
                .frame(height: BarLayout.menuBar).padding(.trailing, 14).frame(maxWidth: .infinity, alignment: .trailing)
            Image(nsImage: CatHead.image(width: 19)).renderingMode(.template)
                .frame(width: 34, height: 22).background(Theme.text.opacity(0.12), in: .rect(cornerRadius: 5))
                .position(x: (layout.panelLeft + layout.right) / 2, y: BarLayout.menuBar / 2)
        }
        .frame(height: BarLayout.menuBar).accessibilityHidden(true)
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Menu bar").font(.system(size: 24, weight: .semibold)).tracking(-0.4).accessibilityAddTraits(.isHeader)
                Text(isEmpty ? "All of them are in your panel." : "Drag what you want to see under the cat. Keep awake always stays.").foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .font(Theme.body).frame(width: layout.panelLeft - 28 - BarLayout.left, alignment: .leading).offset(x: BarLayout.left, y: BarLayout.menuBar + 26)
        }
        .allowsHitTesting(false)
    }
    private var foot: some View {
        HStack(spacing: 10) {
            Button("Done") { if isDragging { isDragging = false } else { close() } }.buttonStyle(ActionButtonStyle(kind: .primary)).frame(width: 84).keyboardShortcut(.cancelAction)
            if bar != .standard { Button("Restore default") { front = nil; arrange(Bar.standard, "Default restored") }.buttonStyle(ActionButtonStyle()).frame(width: 132).transition(.opacity) }
            Spacer(minLength: 0)
        }
        .padding(.leading, BarLayout.left).padding(.bottom, 24)
    }
    /// The panel itself, without its widgets: they are on top.
    private func panel(_ bar: Bar, _ layout: BarLayout) -> some View {
        BarView(bar: bar, figures: figures, open: .constant(nil), isBare: true)
            .background { RoundedRectangle(cornerRadius: 18).fill(Theme.background).shadow(color: Theme.shadow.opacity(0.2), radius: 20, y: 10) }
            .fixedSize().allowsHitTesting(false).accessibilityHidden(true)
            .scaleEffect(layout.scale, anchor: .topTrailing)
            // Without a height: before it is drawn smaller, it can be taller than the page.
            .frame(width: layout.right, height: 0, alignment: .topTrailing).offset(y: layout.panelTop)
            .animation(spring, value: bar).animation(spring, value: layout.scale)
    }
    private func words(_ widget: BarWidget, isTaken: Bool, top: Double, _ layout: BarLayout, _ overflow: Double) -> some View {
        let words = layout.words
        return HStack(spacing: 16) {
            RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.edge, style: StrokeStyle(lineWidth: 1, dash: [4, 3])).opacity(isTaken ? 1 : 0).frame(width: BarLayout.card, height: BarLayout.shelfHeight(widget))
            VStack(alignment: .leading, spacing: 2) {
                Text(widget.name).font(Theme.label)
                Text(widget.words).font(Theme.caption).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: words.width, alignment: .leading).opacity(isTaken ? 0.45 : 1)
        }
        .frame(height: BarLayout.row(widget) - 14).accessibilityHidden(true)
        .modifier(Follow(hand: nil, center: CGPoint(x: BarLayout.left + (BarLayout.card + 16 + Double(words.width)) / 2, y: top + (BarLayout.row(widget) - 14) / 2), scroll: scroll, overflow: overflow))
    }

    // MARK: the widgets

    private func card(_ widget: BarWidget, _ spot: Spot, _ held: Held?, _ layout: BarLayout, _ overflow: Double) -> some View {
        let isHeld = spot == .held, isShelf = if case .shelf = spot { true } else { false }, isPlaced = !isHeld && !isShelf
        let size = if case .panel(let frame, _) = spot { frame.size } else { widget.size }
        let small = BarLayout.shelfScale(widget), scale = isShelf ? small : isHeld ? (held!.isOverPanel ? 1.03 * layout.scale : 1.03 * small) : layout.scale
        let center = switch spot {
        case .panel(let frame, _): layout.center(frame)
        case .shelf(let top, _): CGPoint(x: BarLayout.left + BarLayout.card / 2, y: top + (BarLayout.row(widget) - 14) / 2)
        case .held: CGPoint.zero
        }
        // The button of the dial goes on the corner of the panel.
        let margin = BarLayout.margin(widget), corner = margin > 0 ? 20.0 : 8
        return BarCard(widget: widget, figures: figures, isHeld: isHeld).allowsHitTesting(false)
            .frame(width: size.width, height: size.height, alignment: .top)
            .contentShape(.rect(cornerRadius: 12))
            .background { RoundedRectangle(cornerRadius: 12 + margin).fill(Theme.backdrop).padding(-margin).opacity(isShelf ? 1 : 0) }
            .background { RoundedRectangle(cornerRadius: 12 + margin).fill(Theme.raised).shadow(color: Theme.shadow.opacity(0.22), radius: 18, y: 12).padding(-margin).opacity(isHeld ? 1 : 0) }
            .overlay { if focused == widget, isOutlined, !isHeld { RoundedRectangle(cornerRadius: 12 + margin).strokeBorder(Theme.accent, lineWidth: 2 / scale).padding(isPlaced ? -margin / 2 : -margin) } }
            .overlay(alignment: .topTrailing) { MinusButton { remove(widget, layout) }.scaleEffect(isPlaced ? 1 : 0.01).opacity(isPlaced ? 1 : 0).allowsHitTesting(isPlaced).offset(x: corner, y: -corner) }
            .onTapGesture { if isShelf { add(widget) } else { focused = widget; isOutlined = true } }
            .gesture(drag(widget, center, size, scale, isShelf, layout, overflow))
            .contextMenu { if isShelf { Button("Add") { add(widget) } } else { Button("Remove") { remove(widget, layout) } } }
            .focusable().focusEffectDisabled().focused($focused, equals: widget)
            .onKeyPress { key(widget, $0, isShelf, layout) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isShelf ? "\(widget.name). \(widget.words)" : spoken(widget, shown))
            .accessibilityAddTraits(isShelf ? .isButton : [])
            .accessibilityAction { if isShelf { add(widget) } }
            .accessibilityActions { if !isShelf { actions(widget, layout) } }
            .scaleEffect(scale, anchor: isHeld ? held!.grip : .center)
            .animation(spring, value: scale).animation(spring, value: size)
            .modifier(Follow(hand: isHeld ? hand : nil, center: center, scroll: isShelf ? scroll : nil, overflow: overflow))
            .animation(isHeld ? nil : spring, value: spot)
            .zIndex(isHeld ? 2 : front == widget ? 1 : isPlaced ? 0.8 : 0)
    }
    @ViewBuilder private func actions(_ widget: BarWidget, _ layout: BarLayout) -> some View {
        Button("Move before") { move(widget, shown.moving(widget, by: -1)) }
        Button("Move after") { move(widget, shown.moving(widget, by: 1)) }
        Button("Move up") { move(widget, shown.moving(widget, rows: -1)) }
        Button("Move down") { move(widget, shown.moving(widget, rows: 1)) }
        Button("Remove") { remove(widget, layout) }
    }

    // MARK: what the user does

    private func drag(_ widget: BarWidget, _ center: CGPoint, _ size: CGSize, _ scale: Double, _ isShelf: Bool, _ layout: BarLayout, _ overflow: Double) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("bar"))
            .updating($isPressed) { _, isPressed, _ in isPressed = true }
            .onChanged { value in
                if held == nil {
                    let y = Double(center.y) - (isShelf ? min(scroll.offset, overflow) : 0)
                    let grip = UnitPoint(x: 0.5 + (value.startLocation.x - center.x) / (size.width * scale), y: 0.5 + (Double(value.startLocation.y) - y) / (Double(size.height) * scale))
                    held = Held(widget: widget, grip: grip, isNew: isShelf, bar: shown, isOverPanel: !isShelf)
                    isDragging = true
                    front = widget
                }
                guard isDragging, var now = held else { return }
                hand.center = CGPoint(x: value.location.x - (now.grip.x - 0.5) * widget.size.width, y: value.location.y - (now.grip.y - 0.5) * widget.size.height)
                now.isOverPanel = Double(value.location.x) > layout.panelLeft - 12
                now.bar = now.isOverPanel ? shown.dropping(widget, at: layout.inPanel(middle(value.location, now, layout))) : shown.removing(widget)
                // Most moves change nothing else: only the card in the hand follows.
                if now != held { held = now }
            }
            .onEnded { _ in
                let dropped = isDragging ? held : nil
                if let dropped { arrange(dropped.bar, dropped.isOverPanel ? spoken(widget, dropped.bar) : "\(widget.name) removed") }
                held = nil
                isDragging = false
                if let dropped, !dropped.isOverPanel { reveal(widget, dropped.bar, layout) }
            }
    }
    /// Of the card as it is seen: it turns around the grip when it grows.
    private func middle(_ point: CGPoint, _ held: Held, _ layout: BarLayout) -> CGPoint {
        let size = held.widget.size
        return CGPoint(x: Double(point.x) - (Double(held.grip.x) - 0.5) * Double(size.width) * layout.scale, y: Double(point.y) - (Double(held.grip.y) - 0.5) * Double(size.height) * layout.scale)
    }

    private func arrange(_ new: Bar, _ message: String) {
        bar = bar.arranged(new, hidden: isHidden)
        AccessibilityNotification.Announcement(message).post()
    }
    private func add(_ widget: BarWidget) {
        front = widget
        arrange(shown.adding(widget), "\(widget.name) added")
    }
    private func remove(_ widget: BarWidget, _ layout: BarLayout) {
        let new = shown.removing(widget)
        front = widget
        arrange(new, "\(widget.name) removed")
        reveal(widget, new, layout)
    }
    private func move(_ widget: BarWidget, _ new: Bar?) {
        guard let new else { return }
        front = widget
        arrange(new, spoken(widget, new))
    }
    private func spoken(_ widget: BarWidget, _ bar: Bar) -> String { bar.widgets.firstIndex(of: widget).map { "\(widget.name), \($0 + 1) of \(bar.widgets.count)" } ?? widget.name }
    /// Scrolls the library to a widget that just went there, or that the keyboard reached. `bar` is the new one: the view still has the old one.
    private func reveal(_ widget: BarWidget, _ bar: Bar, _ layout: BarLayout) {
        let shelf = BarLayout.shelf(library(of: bar))
        guard let place = shelf.tops[widget] else { return }
        let offset = min(scroll.offset, layout.overflow(shelf.end)), top = place - offset
        scroll.offset = offset + min(0, top - BarLayout.title - BarLayout.top) + max(0, top + BarLayout.row(widget) - (Double(layout.size.height) - BarLayout.foot))
        reveals += 1
    }

    private func key(_ widget: BarWidget, _ press: KeyPress, _ isShelf: Bool, _ layout: BarLayout) -> KeyPress.Result {
        // The first key only shows where the keyboard is.
        guard isOutlined || press.key == .escape else { isOutlined = true; return .handled }
        switch press.key {
        // macOS keeps Tab for text fields unless its keyboard navigation is on. Past the last one, it goes on to the buttons.
        case .tab, "\u{19}":
            let all = shown.widgets + library, next = (all.firstIndex(of: widget) ?? 0) + (press.modifiers.contains(.shift) ? -1 : 1)
            guard all.indices.contains(next) else { return .ignored }
            focused = all[next]
        case .return where isShelf, .space where isShelf: add(widget)
        case .leftArrow where !isShelf: move(widget, shown.moving(widget, by: -1))
        case .rightArrow where !isShelf: move(widget, shown.moving(widget, by: 1))
        case .upArrow where !isShelf: move(widget, shown.moving(widget, rows: -1))
        case .downArrow where !isShelf: move(widget, shown.moving(widget, rows: 1))
        case .delete where !isShelf, .deleteForward where !isShelf, "\u{7F}" where !isShelf:
            // The next one takes over, to remove several in a row.
            let rank = shown.widgets.firstIndex(of: widget) ?? 0, left = shown.removing(widget).widgets
            remove(widget, layout)
            focused = left.indices.contains(rank) ? left[rank] : left.last
        default: return .ignored
        }
        return .handled
    }
}
