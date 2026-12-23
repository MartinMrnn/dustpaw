import SwiftUI

/// What the middle of the page shows around the cat.
struct Cast: Equatable {
    var things: [Thing] = []
    /// The part of the ring Mole is in, and how many there are.
    var current: Int?, parts = 0
    var isWhole = false
    var hasFailed = false
    var page = Page.overview
    var run: Date?
    /// Settings keep their place around the ring.
    var isFixed = false
    /// Some of it goes to the Trash.
    var hasBin = false
}

extension Model {
    /// Nothing to decide and nothing to read: the cat has the page to itself.
    var isOnStage: Bool {
        guard page.action != nil else { return false }
        guard current == nil, let report else { return true }
        return isCelebrating || report.isEmpty
    }

    var cast: Cast {
        guard isOnStage, let action = page.action else { return Cast(page: page) }
        var cast = Cast(parts: action == .clean ? Run.areas.count : Report.order.count, page: page, isFixed: action == .optimize)
        guard let run = current else {
            if report == nil { cast.things = action == .clean ? Run.areas.map { Thing(id: $0.title, name: $0.name, icon: $0.icon, mark: .waiting) } : settings(nil) }
            else if isCelebrating { cast.parts = 0; cast.hasBin = report?.block(.binned) != nil } else { cast.isWhole = true }
            return cast
        }
        cast.run = run.started
        cast.parts = max(run.expectedSections, run.sections.count)
        cast.current = run.sections.isEmpty ? nil : run.sections.count - 1
        cast.hasFailed = failure != nil
        cast.hasBin = action == .clean && !run.isPreview && failure == nil && report?.binned(selection).isEmpty == false
        if action == .optimize { cast.things = settings(run) } else { cast.things = run.isPreview ? Orbit.heaviest(found(run)) : Orbit.heaviest(chosen) }
        return cast
    }

    /// What Mole prints while it looks. The files behind each line only come with the report.
    private func found(_ run: Run) -> [Thing] {
        run.sections.flatMap { section in
            section.steps.enumerated().filter { ($1.status == .done || $1.status == .review) && $1.bytes > 0 }.map { n, step in
                let name = Report.name(of: step)
                return Thing(id: "\(section.id)/\(n)", name: name, bytes: step.bytes, parts: [name.replacing(/\ (?:caches?|logs?|data|code cache)\b.*$/.ignoresCase(), with: "")], icon: Run.areas.first { $0.title == section.title }?.icon ?? .package)
            }
        }
    }
    /// What the user ticked and is still there.
    private var chosen: [Thing] {
        guard let report else { return [] }
        let rows = report.isPickable ? report.choices.flatMap(\.rows) + report.binned(selection) : report.choices.flatMap(\.rows).map { row in var row = row; row.files = [.init(name: row.name, bytes: row.bytes, parts: [])]; return row }
        return rows.flatMap { row in (row.files ?? []).map { (Report.Pick(card: row.name, file: $0.name), $0) } }
            .filter { (!report.isPickable || selection.contains($0.0)) && !eaten.contains($0.0) }
            .map { Thing(id: "\($0.0.card)/\($0.0.file)", name: $0.1.name, bytes: $0.1.bytes, parts: $0.1.parts, icon: Icon.of($0.0.card)) }
    }
    private func settings(_ run: Run?) -> [Thing] {
        // The repair only goes through what can be improved.
        let toDo = run?.isPreview == false ? report?.block(.improvement)?.rows.map(\.name) : nil
        return Report.order.filter { toDo?.contains($0.value.name) ?? true }.map { title, task in
            let n = run?.sections.firstIndex { $0.title == title }, isLast = n == (run?.sections.count ?? 0) - 1
            let mark: Thing.Mark = switch n.map({ Report.outcome(run!.sections[$0]) }) {
            case nil: .waiting
            case _ where isLast && isRunning: .now
            case .improvement: run!.isPreview ? .fix : .fine
            case .fine: .fine
            default: .aside
            }
            return Thing(id: title, name: task.name, icon: Icon.of(task.name), mark: mark)
        }
    }

    /// The first words under the cat. `mood` keeps still while Mole works: VoiceOver would read out every figure.
    var headline: (title: String, detail: String) {
        let mood = mood
        guard let run = current, isRunning, !isStopping else { return (mood.title, mood.detail) }
        let area = run.sections.last.map { label(section: $0.title) } ?? ""
        guard run.action == .clean else { return (mood.title, !run.isPreview ? mood.detail : area.isEmpty ? "" : area + ".") }
        let sum = run.isPreview ? run.sections.reduce(0) { $0 + $1.bytes } : freed
        // Good to 3 %: Mole counts some files twice until its report.
        let about = sum >= 1e9 ? "≈ \((sum / 1e9).formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_US"))))\u{00A0}GB" : "≈ \(Int(sum / 1e6))\u{00A0}MB"
        let isName = area.hasPrefix("Apple") || area.hasPrefix("Time") || area.hasPrefix("macOS") || area.hasPrefix("iPhone")
        return (sum < 1e6 ? mood.title : run.isPreview ? "\(about) so far." : "\(about) freed.",
                !run.isPreview ? mood.detail : area.isEmpty ? "" : "Looking through \(isName ? area : area.prefix(1).lowercased() + area.dropFirst()).")
    }
    /// How long the last whole scan took.
    func lastTime(_ action: Action) -> Double? { reports.last { $0.action == action && $0.isPreview && $0.seconds != nil }?.seconds }

    /// Where a thing goes once it leaves the ring.
    func way(of thing: Thing) -> Orbit.Way {
        if thing.mark != nil { return .gone }
        if current != nil { return isRunning && current?.isPreview == false ? .eaten : .gone }
        guard let report else { return .gone }
        if !report.isPreview {
            for block in report.blocks { for row in block.rows where row.files?.contains(where: { "\(row.name)/\($0.name)" == thing.id }) == true || row.name == thing.name {
                return block.kind == .removed ? .eaten : block.kind == .binned && isCelebrating ? .binned : .card(CardView.id(block.kind, row))
            } }
            return .gone
        }
        return report.card(of: thing).map { .card($0) } ?? .gone
    }
}

extension Report {
    /// Nothing found: no card worth a page.
    var isEmpty: Bool { stop == nil && skippedApps == nil && blocks.allSatisfy { $0.kind == .fine } }

    /// The card that holds what Mole called "npm cache" during the scan: a file of the same name, else the kind of place it was found in, else the heaviest.
    func card(of thing: Thing) -> String? {
        let cards = blocks.flatMap { block in block.rows.map { (id: CardView.id(block.kind, $0), row: $0) } }
        let word = thing.name.split(separator: " ").first.map { $0.lowercased() } ?? ""
        return (cards.first { $0.row.name == thing.name } ?? cards.first { $0.row.files?.contains { $0.name.lowercased().hasPrefix(word) } == true }
            ?? cards.first { Icon.of($0.row.name) == thing.icon } ?? cards.max { $0.row.bytes < $1.row.bytes })?.id
    }
}

// MARK: drawing

/// The ring and what turns on it: once behind the cat, once in front.
struct OrbitView: View {
    let orbit: Orbit
    let cast: Cast
    let stage: Stage
    let isFront: Bool
    var cards: [String: CGRect] = [:]
    /// Something flies: more frames than for the slow turn.
    let isFast: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        ZStack(alignment: .topLeading) {
            ring
            if isFront, cast.hasBin {
                IconView(.trash, size: 30).foregroundStyle(Theme.secondary).frame(width: 52, height: 52).background(Theme.backdrop, in: .rect(cornerRadius: 15)).position(stage.bin).transition(.opacity)
            }
            ThingsView(orbit: orbit, cast: cast, stage: stage, isFront: isFront, cards: cards, isFast: isFast, framesPerSecond: activeState == .inactive ? 12 : isFast ? 60 : 30, isStill: reduceMotion)
        }
        .frame(width: stage.size.width, height: stage.size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// One stroke per area of the Mac, blue once Mole is done with it.
    private var ring: some View {
        ForEach(0..<cast.parts, id: \.self) { i in
            if Arc.isFront(i, of: cast.parts) == isFront {
                let isDone = cast.isWhole || (cast.current.map { i < $0 } ?? false)
                Arc(index: i, count: cast.parts, stage: stage).stroke(isDone ? Theme.bright : Color(hex: 0xD5DDE6), style: Arc.style)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: cast.current)
    }
}

private struct Arc: Shape {
    let index: Int, count: Int
    let stage: Stage
    static let style = StrokeStyle(lineWidth: 3, lineCap: .round)
    /// From the top, clockwise.
    private static func edges(_ index: Int, _ count: Int) -> (Double, Double) { let step = 2 * Double.pi / Double(count); return (Double(index) * step - .pi / 2 + 0.045, Double(index + 1) * step - .pi / 2 - 0.045) }
    static func isFront(_ index: Int, of count: Int) -> Bool { let (a, b) = edges(index, count); return sin((a + b) / 2) >= 0 }
    func path(in rect: CGRect) -> Path {
        let (a, b) = Self.edges(index, count)
        return Path { $0.addLines((0...10).map { stage.point(a + (b - a) * Double($0) / 10) }) }
    }
}

/// Each thing is drawn once, then its picture moves. Going through SwiftUI at every step took four times the processor.
private struct ThingsView: NSViewRepresentable {
    let orbit: Orbit, cast: Cast, stage: Stage
    let isFront: Bool
    let cards: [String: CGRect]
    let isFast: Bool
    let framesPerSecond: Float
    let isStill: Bool

    func makeNSView(context: Context) -> Box { Box() }
    func updateNSView(_ box: Box, context: Context) { box.view = self }

    final class Box: NSView {
        var view: ThingsView? { didSet { show(); pace() } }
        private var link: CADisplayLink?
        private struct Picture { let thing: Thing; let isOff: Bool; let layer = CALayer(), ink = CALayer(), name = CALayer() }
        private var pictures: [String: Picture] = [:]
        private let now = CAShapeLayer()
        private var pulse: (index: Int, count: Int, stage: Stage, hasFailed: Bool)?

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            now.fillColor = nil; now.lineWidth = Arc.style.lineWidth; now.lineCap = .round
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // It stops on its own when the window is out of sight or the screen is off.
            link?.invalidate(); link = nil
            if window != nil { link = displayLink(target: self, selector: #selector(show)); link?.add(to: .main, forMode: .common); show(); pace() }
        }
        private func pace() {
            guard let view, let link else { return }
            link.isPaused = view.isStill || view.orbit.isEmpty || view.orbit.isResting && !view.isFast
            let range = CAFrameRateRange(minimum: view.framesPerSecond, maximum: view.framesPerSecond, preferred: view.framesPerSecond)
            if link.preferredFrameRateRange != range { link.preferredFrameRateRange = range }
        }

        @objc private func show() {
            guard let view, window != nil else { return }
            let date = Date.now
            CATransaction.begin(); CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            follow(view)
            var gone = Set(pictures.keys)
            for item in view.orbit.items {
                gone.remove(item.id)
                let picture = picture(item.thing, isOff: view.cast.hasFailed), spot = view.orbit.spot(item, at: date, on: view.stage, cards: view.cards, isStill: view.isStill)
                guard let spot, spot.isFront == view.isFront else { picture.layer.opacity = 0; continue }
                picture.layer.opacity = Float(spot.opacity); picture.ink.opacity = Float(spot.ink)
                picture.layer.position = CGPoint(x: spot.point.x, y: view.stage.size.height - spot.point.y)
                picture.layer.zPosition = spot.scale
                picture.layer.transform = CATransform3DRotate(CATransform3DMakeScale(spot.scale, spot.scale, 1), -spot.turn * .pi / 180, 0, 0, 1)
                let isNamed: Float = spot.isNamed ? 1 : 0
                if picture.name.opacity != isNamed {
                    let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = picture.name.opacity; fade.duration = view.isStill ? 0 : 0.25
                    picture.name.add(fade, forKey: "fade"); picture.name.opacity = isNamed
                }
            }
            for id in gone { pictures.removeValue(forKey: id)?.layer.removeFromSuperlayer() }
        }

        private func picture(_ thing: Thing, isOff: Bool) -> Picture {
            let old = pictures[thing.id]
            if let old, old.thing == thing, old.isOff == isOff { return old }
            let new = Picture(thing: thing, isOff: isOff), size = draw(ThingView(thing: thing).brightness(1), in: new.layer)
            draw(ThingView(thing: thing).grayscale(isOff ? 1 : 0).opacity(isOff ? 0.55 : 1), in: new.ink)
            new.ink.position = CGPoint(x: size.width / 2, y: size.height / 2)
            new.layer.addSublayer(new.ink)
            if thing.mark == nil {
                let name = draw(NameView(thing: thing), in: new.name)
                new.name.position = CGPoint(x: size.width / 2, y: 12 - 4 - name.height / 2 + 6)
                new.name.opacity = old?.name.opacity ?? 0
                new.layer.addSublayer(new.name)
            }
            layer?.addSublayer(new.layer)
            // Checked, or improved: from one picture to the other.
            if old != nil { let fade = CATransition(); fade.duration = 0.25; new.ink.add(fade, forKey: "fade") }
            old?.layer.removeFromSuperlayer()
            pictures[thing.id] = new
            return new
        }
        /// With room around it for the shadow.
        @discardableResult private func draw(_ view: some View, in layer: CALayer) -> CGSize {
            let renderer = ImageRenderer(content: view.padding(12))
            // Sharp at its largest too, in front of the cat.
            renderer.scale = (window?.backingScaleFactor ?? 2) * 1.1
            guard let image = renderer.cgImage else { return .zero }
            layer.contents = image
            layer.bounds.size = CGSize(width: Double(image.width) / renderer.scale, height: Double(image.height) / renderer.scale)
            return layer.bounds.size
        }

        /// The area Mole is in. The system runs the pulse on its own.
        private func follow(_ view: ThingsView) {
            guard let current = view.cast.current, view.cast.run != nil, Arc.isFront(current, of: view.cast.parts) == view.isFront else { now.removeFromSuperlayer(); pulse = nil; return }
            let new = (current, view.cast.parts, view.stage, view.cast.hasFailed)
            if let pulse, pulse == new { return }
            pulse = new
            var flip = CGAffineTransform(translationX: 0, y: view.stage.size.height).scaledBy(x: 1, y: -1)
            now.path = Arc(index: current, count: view.cast.parts, stage: view.stage).path(in: .zero).cgPath.copy(using: &flip)
            now.strokeColor = NSColor(view.cast.hasFailed ? Mood.Level.critical.fill : Theme.bright).cgColor
            now.removeAllAnimations()
            layer?.insertSublayer(now, at: 0)
            guard !view.cast.hasFailed, !view.isStill else { return }
            let beat = CABasicAnimation(keyPath: "opacity"); beat.fromValue = 1; beat.toValue = 0.2; beat.duration = 0.65
            beat.autoreverses = true; beat.repeatCount = .infinity; beat.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            now.add(beat, forKey: "beat")
        }
    }
}

private struct NameView: View {
    let thing: Thing
    var body: some View {
        VStack(spacing: 0) {
            Text(thing.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
            Text(bytes(thing.bytes)).font(.system(size: 11)).foregroundStyle(Theme.secondary).monospacedDigit()
        }
        .fixedSize().shadow(color: .white, radius: 2).shadow(color: .white, radius: 2)
    }
}

/// A file, or a setting with its mark.
private struct ThingView: View {
    let thing: Thing

    var body: some View {
        if let mark = thing.mark { tile(mark) } else { FileSheet(file: .init(name: thing.name, bytes: thing.bytes, parts: thing.parts), icon: thing.icon, height: thing.size * 1.06) }
    }

    private func tile(_ mark: Thing.Mark) -> some View {
        let isBlue = mark == .fix
        return IconView(thing.icon, size: thing.size * 0.47).foregroundStyle(isBlue ? .white : Theme.accent)
            .frame(width: thing.size * 0.84, height: thing.size * 0.84)
            .background { RoundedRectangle(cornerRadius: thing.size * 0.22).fill(LinearGradient(colors: isBlue ? [Color(hex: 0x5BA0FF), Color(hex: 0x1F6FE5)] : [.white, Color(hex: 0xF1F6FD)], startPoint: .top, endPoint: .bottom)) }
            .compositingGroup()
            .shadow(color: Theme.text.opacity(0.3), radius: 0.5).shadow(color: Theme.text.opacity(0.12), radius: 6, y: 5)
            .overlay(alignment: .bottomTrailing) {
                if mark == .fine || mark == .aside {
                    IconView(mark == .fine ? .circleCheckSolid : .circleMinusSolid).foregroundStyle(mark == .fine ? Mood.Level.good.fill : Theme.neutral).background(.white, in: .circle).offset(x: 5, y: 5)
                }
            }
    }
}

/// Puts the ring behind and in front of the page, and sends each thing where it belongs.
struct StageSet: ViewModifier {
    let stage: Stage
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What is drawn. On a change of page, the old one stays until it is out of sight.
    @State private var cast = Cast()
    @State private var orbit = Orbit()
    /// Until when something flies or makes room.
    @State private var flight: Date?
    /// Where the cards were: files leave from there once the cards are gone.
    @State private var seats: [String: CGRect] = [:]
    /// The newest find, and until when the cat looks at it.
    @State private var prey: (id: String, until: Date)?

    func body(content: Content) -> some View {
        content
            .background { OrbitView(orbit: orbit, cast: cast, stage: stage, isFront: false, isFast: flight != nil).opacity(model.isOnStage ? 1 : 0).animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: model.isOnStage) }
            .overlayPreferenceValue(CardFrames.self) { frames in
                GeometryReader { geo in
                    let cards = frames.mapValues { geo[$0] }
                    OrbitView(orbit: orbit, cast: cast, stage: stage, isFront: true, cards: cards, isFast: flight != nil)
                        .onChange(of: cards, initial: true) { if !$1.isEmpty { seats = $1 } }
                }
            }
            .onChange(of: model.cast, initial: true) { if $1.page == cast.page || reduceMotion { show($1) } }
            .task(id: model.page) {
                guard model.page != cast.page else { return }
                try? await Task.sleep(for: .seconds(PageTurn.out))
                if !Task.isCancelled { show(model.cast) }
            }
            .task(id: flight) {
                guard let flight else { return }
                try? await Task.sleep(for: .seconds(flight.timeIntervalSinceNow))
                if !Task.isCancelled { orbit.sweep(at: .now); self.flight = nil }
            }
            .task(id: model.isOnStage && model.isRunning && !reduceMotion) { if model.isOnStage, model.isRunning, !reduceMotion { await chase() } }
    }

    private func show(_ new: Cast) {
        let old = cast
        var cut = Transaction(); cut.disablesAnimations = old.page != new.page
        withTransaction(cut) { cast = new }
        follow(old, new)
    }
    private func follow(_ old: Cast, _ new: Cast) {
        let now = Date.now, isSame = old.page == new.page
        if !isSame { orbit = Orbit(); prey = nil }
        if new.page.action == nil { return }
        guard !isSame || old.things != new.things || old.current != new.current || orbit.isEmpty && !new.things.isEmpty else { return }
        let known = Set(orbit.items.map(\.id)), before = orbit.meals
        if new.isFixed {
            orbit.turn(at: 0, from: now)
            orbit.show(steps: new.things, current: model.current?.isPreview == false ? 0 : max(0, new.current ?? 0), at: now, exit: model.way)
        } else {
            orbit.turn(at: model.current?.isPreview == false ? 0.3 : 0.17, from: now)
            orbit.show(new.things, at: now, from: { isSame ? start(of: $0) : nil }, exit: model.way)
        }
        flight = max(now.addingTimeInterval(1.2), orbit.end ?? now)
        guard !reduceMotion, isSame else { return }
        if new.run != nil, new.things.count == old.things.count + 1, let find = new.things.first(where: { !known.contains($0.id) }) {
            prey = (find.id, now.addingTimeInterval(2.2))
            CatWebView.current?.play("hop")
        }
        for meal in orbit.meals where !before.contains(meal) {
            Task { try? await Task.sleep(for: .seconds(max(0, meal.timeIntervalSinceNow))); CatWebView.current?.play("gulp") }
        }
    }

    /// A find comes from outside, a chosen file from its card.
    private func start(of thing: Thing) -> CGPoint? {
        guard let run = model.current else { return stage.cat }
        if run.isPreview { return CGPoint(x: Bool.random() ? -60 : stage.size.width + 60, y: stage.cat.y - .random(in: 100...220)) }
        let card = thing.id.split(separator: "/").first.map(String.init) ?? ""
        return seats.first { $0.key.hasSuffix("/\(card)") }.map { CGPoint(x: $0.value.midX, y: $0.value.midY - 20) }
    }

    /// The cat follows the newest find, or whatever passes in front when the pointer is not there to be followed.
    private func chase() async {
        guard let cat = CatWebView.current else { return }
        defer { cat.prey = nil }
        while !Task.isCancelled {
            let now = Date.now, spots = orbit.items.compactMap { item in orbit.spot(item, at: now, on: stage).map { (item, $0) } }
            let target = spots.first { $0.0.exit != nil } ?? spots.first { $0.0.id == prey?.id && now < prey!.until } ?? (cat.pointer == nil ? spots.max { $0.1.scale < $1.1.scale } : nil)
            // The page sits right of the menu, 8 points under the top.
            if cat.window?.occlusionState.contains(.visible) == true { cat.prey = target.map { CGPoint(x: $0.1.point.x + 208, y: $0.1.point.y + 8) } }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }
}
