import SwiftUI

/// The way back, in front of the path. A page without a path says where it leads.
struct BackButton: View {
    static let size = 22.0
    var root: Block?
    var isNamed = false
    @Environment(Model.self) private var model
    @State private var isHovered = false

    var body: some View {
        ZStack {
            // On an older report, the button next to it says the same.
            if let place = model.behind(root), !model.isOld {
                Button { model.goBack(root) } label: {
                    HStack(spacing: 8) {
                        IconView(.arrowUp).rotationEffect(.degrees(-90)).frame(width: Self.size, height: Self.size)
                            .background(isHovered ? Theme.hover : Theme.raised, in: .rect(cornerRadius: 7))
                            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.edge) }
                        if isNamed { Text(place.page.rawValue).font(.system(size: 12.5)).foregroundStyle(Theme.accent) }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).onHover { isHovered = $0 }
                .help("Back (⌘[), or two fingers to the right")
                .accessibilityLabel("Back to \(place.page == model.page ? root?.way(place.trail).last?.name ?? "" : place.page.rawValue)").transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: model.behind(root) == nil)
    }
}

/// ⌘[ on every page, and two fingers out by the door that led here: inside a page of blocks, they have their own. Always there: on the button itself, that changes as it is used, it went up twice.
struct BackKey: View {
    @Environment(Model.self) private var model
    @Environment(FilesModel.self) private var files
    @Environment(AIModel.self) private var ai
    @Environment(DaysModel.self) private var days
    @Environment(MapModel.self) private var rooms

    var body: some View {
        Button("Back") { model.goBack(root) }
            .keyboardShortcut("[", modifiers: .command).opacity(0).accessibilityHidden(true)
            .modifier(SwipesBack { model.isLeaving(root) } move: { _ in } end: { if $0 { model.goBack(root) } })
            // Here, whatever the page shows: a list, blocks, or only that nothing is left.
            .onChange(of: root) { model.cut(to: root) }
    }
    private var root: Block? { switch model.page { case .files: files.root(rooms); case .dev: ai.blocks; case .calendar: days.root; default: nil } }
}

/// Two fingers to the right, as in a browser. A scroll that started up or down stays one, wherever it goes next.
struct Swipe {
    enum Step: Equatable { case start, move(Double), end(isBack: Bool), rest }
    /// To go all the way, in points.
    static let whole = 300.0
    private var isFresh = false, isMine = false, far: Double?, last = 0.0
    init() {}

    /// Nil for a scroll like any other.
    mutating func take(_ phase: NSEvent.Phase, x: Double, y: Double, isMomentum: Bool = false) -> Step? {
        // What a trackpad still sends once the fingers have left.
        if isMomentum { return isMine ? .rest : nil }
        if phase == .began { (isFresh, isMine, far) = (true, false, nil) }
        if let far {
            if phase == .ended || phase == .cancelled { self.far = nil; return .end(isBack: phase == .ended && (far > Self.whole / 3 || last > 12)) }
            (self.far, last) = (max(0, far + x), x)
            return .move(min(1, self.far! / Self.whole))
        }
        // The first event may not have moved yet.
        guard isFresh, phase == .began || phase == .changed, x != 0 || y != 0 else { return nil }
        isFresh = false
        guard x > abs(y) else { return nil }
        (isMine, far, last) = (true, x, x)
        return .start
    }
    /// There is nowhere to go back to: a scroll after all.
    mutating func give() { (isMine, far) = (false, nil) }
}

struct SwipesBack: ViewModifier {
    /// To the left: the next page.
    var isForward = false
    /// False when there is nowhere to go.
    let start: () -> Bool
    /// How far the fingers are, from 0 to 1.
    let move: (Double) -> Void
    let end: (_ isBack: Bool) -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var monitor: Any?
    /// The monitor is made once, and what is on the page changes: it asks the last one.
    private final class Last { var start: () -> Bool = { false }, move: (Double) -> Void = { _ in }, end: (Bool) -> Void = { _ in } }
    @State private var last = Last()

    func body(content: Content) -> some View {
        // Nothing moves under the widgets of the menu bar, or under the welcome.
        let isEnabled = isEnabled
        (last.start, last.move, last.end) = ({ isEnabled && start() }, move, end)
        return content.onAppear {
            var swipe = Swipe()
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                // "Swipe between pages", in the settings of macOS.
                guard NSEvent.isSwipeTrackingFromScrollEventsEnabled, let window = event.window, window.attachedSheet == nil, window.sheetParent == nil,
                      let step = swipe.take(event.phase, x: isForward ? -event.scrollingDeltaX : event.scrollingDeltaX, y: event.scrollingDeltaY, isMomentum: !event.momentumPhase.isEmpty) else { return event }
                switch step {
                case .start: if !last.start() { swipe.give(); return event }
                case .move(let far): last.move(far)
                case .end(let isBack): last.end(isBack)
                case .rest: break
                }
                return nil
            }
        }
        .onDisappear { monitor.map(NSEvent.removeMonitor); monitor = nil }
    }
}
