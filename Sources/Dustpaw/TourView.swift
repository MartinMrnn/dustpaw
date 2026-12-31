import SwiftUI

/// How a project fills a Mac, then what changes when each thing goes. One map, one click a step.
struct TourView: View {
    let close: () -> Void
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index: Int
    /// It opened on the summary: nothing was seen before it, so one button leads to the start.
    @State private var isDirect: Bool
    /// On their way to the Trash, or in it.
    @State private var away: Set<TourThing> = []
    /// What went has landed: the map and the words say what changed.
    @State private var isTold = false
    /// One more each time something lands.
    @State private var landed = 0
    /// The five things have come out from behind the cat.
    @State private var isOut = false
    /// How far two fingers pull the page: 1 is the next one.
    @State private var pull = 0.0

    init(index: Int = 0, close: @escaping () -> Void) { self.close = close; _index = State(initialValue: index); _isDirect = State(initialValue: index > 0) }

    private var step: TourStep { TourStep.all[index] }
    private var isLast: Bool { index == TourStep.all.count - 1 }
    /// The second half, where things go.
    private var isGoing: Bool { !step.leaves.isEmpty }

    var body: some View {
        GeometryReader { geo in
            let set = TourSet(size: geo.size)
            ZStack(alignment: .topLeading) {
                Theme.background
                links(set)
                ForEach(TourThing.allCases, id: \.self) { thing in
                    TourGhost(thing: thing, size: set.card).opacity(away.contains(thing) && step != .trash ? 1 : 0).animation(.easeOut(duration: 0.25), value: away).position(set.spot(thing))
                }
                // The Trash comes in when it has something to say, and the cat makes room.
                TourCat(height: 128 * set.k, act: (step == .trash || isLast) && isTold ? .cheering : .clean).position(x: isLast ? set.sumCat.x : set.cat.x - (isGoing ? 62 * set.k : 0), y: isLast ? set.sumCat.y : set.cat.y)
                TourBin(count: isTold ? away.count : 0, side: 88 * set.k, landed: landed).position(x: set.middle + 66 * set.k, y: set.ground - 46 * set.k)
                    .scaleEffect(isGoing || reduceMotion ? 1 : 0.7, anchor: .init(x: (set.middle + 66 * set.k) / geo.size.width, y: set.ground / geo.size.height)).opacity(isGoing ? 1 : 0).accessibilityHidden(!isGoing)
                ForEach(TourThing.allCases, id: \.self) { thing in card(thing, set) }
                if isLast { TourSum(isTold: isTold).offset(x: reduceMotion ? 0 : pull * -40).position(x: set.middle, y: set.sum + TourSum.size.height / 2).transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.15)), removal: .opacity.animation(.easeIn(duration: 0.1)))) }
                words.opacity(isLast ? 0 : 1).accessibilityHidden(isLast).frame(width: 900, height: TourSet.words, alignment: .top).offset(x: reduceMotion ? 0 : pull * -40).position(x: set.middle, y: set.said)
                buttons.position(x: set.middle, y: set.button)
                PageDots(names: TourStep.all.map(\.title), index: index, go: go).position(x: set.middle, y: set.button + 42)
            }
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.6, bounce: 0.2), value: index)
            .overlay(alignment: .topTrailing) {
                Button("Close", action: close).buttonStyle(.plain).font(Theme.label).foregroundStyle(Theme.secondary).padding(20).contentShape(.rect).keyboardShortcut(.cancelAction)
            }
        }
        .background { keys }
        .modifier(SwipesBack { index > 0 } move: { pull = -$0 } end: { swiped($0 ? -1 : 0) })
        .modifier(SwipesBack(isForward: true) { !isLast } move: { pull = $0 } end: { swiped($0 ? 1 : 0) })
        .task(id: index) { await play() }.onAppear { isOut = true }
    }

    // MARK: the map

    private func card(_ thing: TourThing, _ set: TourSet) -> some View {
        let isHello = step == .hello, isBare = isHello || isLast, isAlone = step == .comes(.project), isHere = isHello ? isOut : TourStep.things(at: index).contains(thing), isAway = away.contains(thing)
        let spot = isHello ? set.around(thing) : isLast ? set.column(thing) : set.spot(thing, isAlone: isAlone)
        // Each one comes out of what makes it.
        let birth = isHello ? set.cat : set.spot(!isAlone && (thing == .temporary || thing == .talk) ? .talk : .project, isAlone: isAlone), order = TourThing.allCases.firstIndex(of: thing) ?? 0
        return TourCard(thing: thing, size: set.card, effect: effect(thing), isPiled: step == .done && thing != .project && thing != .talk, isChosen: isHere && !isAway && step == .comes(thing), isBare: isBare || isAlone && thing != .project)
            .animation(.easeOut(duration: 0.3).delay(step == .done && !reduceMotion ? 0.25 + Double(order) * 0.08 : 0), value: step == .done)
            .modifier(TourFlight(t: isAway ? 1 : 0, to: CGSize(width: set.middle + 66 * set.k - spot.x, height: set.ground - 66 * set.k - spot.y), isCalm: reduceMotion))
            .scaleEffect(isHello && isHere ? 1.25 : isLast ? 1 / set.k : isHere || reduceMotion ? 1 : 0.6).opacity(isHere ? 1 : 0)
            .position(isHere || reduceMotion ? spot : birth).zIndex(isAway || step == .goes(thing) ? 2 : thing == .project || thing == .talk ? 1 : 0)
            .accessibilityElement(children: .ignore).accessibilityLabel(thing.name).accessibilityValue(effect(thing)?.brief ?? thing.line).accessibilityHidden(isBare || !isHere || isAway)
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.6, bounce: 0.3).delay(0.3 + Double(order) * 0.07), value: isOut)
    }
    private func effect(_ thing: TourThing) -> TourThing.Effect? {
        if step == .done, thing == .project { return .init(kind: .stays, brief: "Has the new search", title: "", text: "") }
        guard case .goes(let gone) = step, isTold, !step.leaves.contains(thing) else { return nil }
        return thing == .project ? gone.effects.project : thing == .talk ? gone.effects.talk : nil
    }

    @ViewBuilder private func links(_ set: TourSet) -> some View {
        let w = set.card.width / 2 + 7, h = set.card.height / 2 + 6, project = set.spot(.project), talk = set.spot(.talk), copy = set.spot(.copy), build = set.spot(.build), temporary = set.spot(.temporary)
        let here = TourStep.things(at: index)
        // Until there is a copy, the conversation is about the project itself.
        TourLink(from: CGPoint(x: talk.x - w, y: talk.y), to: CGPoint(x: project.x + w, y: project.y), words: step == .goes(.project) ? "took place in" : "is about", isOn: isOn(.talk, .project) && !here.contains(.copy), isChosen: step == .comes(.talk))
        TourLink(from: CGPoint(x: project.x + w, y: project.y), to: CGPoint(x: copy.x - w, y: copy.y), words: "is copied into", isOn: isOn(.project, .copy), isChosen: step == .comes(.copy))
        TourLink(from: CGPoint(x: talk.x - w, y: talk.y), to: CGPoint(x: copy.x + w, y: copy.y), words: "takes place in", isOn: isOn(.talk, .copy), isChosen: step == .comes(.copy))
        TourLink(from: CGPoint(x: talk.x, y: talk.y + h), to: CGPoint(x: temporary.x, y: temporary.y - h), words: "keeps its drafts in", isOn: isOn(.talk, .temporary), isChosen: step == .comes(.temporary))
        TourLink(from: CGPoint(x: project.x, y: project.y + h), to: CGPoint(x: build.x, y: build.y - h), words: "needs them to start", isOn: isOn(.project, .build), isChosen: step == .comes(.build))
    }
    private func isOn(_ one: TourThing, _ other: TourThing) -> Bool {
        let here = TourStep.things(at: index)
        return !isLast && here.contains(one) && here.contains(other) && !away.contains(one) && !away.contains(other)
    }

    // MARK: the words

    private var words: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                Text(step.chapter).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.secondary)
                Text("\(Text(step.opening))\(Text(step.answer?.words ?? "").foregroundStyle(isTold ? step.answer?.kind.ink ?? Theme.text : Theme.text))").font(.system(size: 28, weight: .semibold)).tracking(-0.6).padding(.top, 4).accessibilityAddTraits(.isHeader)
                HStack(alignment: .top, spacing: 8) { ForEach(Array(step.notes.enumerated()), id: \.offset) { n, note in TourNote(note: note).modifier(TourTold(isOn: isRead, delay: Double(n) * 0.1)) } }
                    .frame(height: 118).padding(.top, 12)
            }
            .id(index)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: reduceMotion ? 0 : 10)).animation(.spring(duration: 0.45, bounce: 0.1).delay(0.08)), removal: .opacity.animation(.easeIn(duration: 0.1))))
        }
    }
    /// What changes is only said once the thing has landed.
    private var isRead: Bool { if case .goes = step { isTold } else { true } }

    private var buttons: some View {
        Button(isLast ? "Got it" : step == .hello ? "Start" : "Next") { if isLast { close() } else { go(index + 1) } }.buttonStyle(ActionButtonStyle(kind: .primary)).frame(width: 150).keyboardShortcut(.defaultAction)
            .overlay(alignment: .leading) {
                Button(isDirect ? "See the tour" : "Back") { go(isDirect ? 0 : index - 1) }.buttonStyle(ActionButtonStyle()).frame(width: isDirect ? 124 : 84).offset(x: isDirect ? -132 : -92).opacity(index == 0 ? 0 : 1).disabled(index == 0).accessibilityHidden(index == 0)
            }
    }
    private var keys: some View {
        ZStack {
            Button("Back") { go(index - 1) }.keyboardShortcut("[", modifiers: .command)
            Button("Back") { go(index - 1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("Next") { go(index + 1) }.keyboardShortcut(.rightArrow, modifiers: [])
        }
        .opacity(0).accessibilityHidden(true)
    }

    // MARK: from step to step

    private func go(_ to: Int) { if TourStep.all.indices.contains(to), to != index { isTold = false; isDirect = false; index = to } }
    private func swiped(_ by: Int) {
        withAnimation(.spring(duration: 0.35, bounce: 0)) { pull = 0 }
        go(index + by)
    }
    /// What went on the last step comes back, then this one goes. Another click, and the rest is skipped.
    private func play() async {
        let back = reduceMotion ? Animation.easeOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.25)
        withAnimation(back) { away = []; isTold = false }
        say(isRead ? [step.title, spoken] : [step.title])
        switch step {
        case .hello, .comes, .done: break
        case .goes:
            guard await pause(0.75) else { return }
            await land(step.leaves)
            say([spoken])
        case .trash:
            guard await pause(0.6) else { return }
            await land(step.leaves)
            guard await pause(0.9) else { return }
            for (n, thing) in TourThing.allCases.reversed().enumerated() { _ = withAnimation(back.delay(reduceMotion ? 0 : Double(n) * 0.09)) { away.remove(thing) } }
            if !reduceMotion { CatWebView.current?.play("hop") }
        case .sum:
            model.isTourSeen = true
            guard await pause(0.45) else { return }
            isTold = true
        }
    }
    private var spoken: String { isLast ? TourCase.allCases.map { one in "\(one.title). " + TourCase.things.map { "\($0.short): \(one.verdict($0).title)." }.joined(separator: " ") }.joined(separator: " ") : step.notes.map { "\($0.label): \($0.title). \($0.text)" }.joined(separator: " ").replacing("**", with: "") }
    private func say(_ words: [String]) { AccessibilityNotification.Announcement(words.joined(separator: " ")).post() }
    private func land(_ things: [TourThing]) async {
        for (n, thing) in things.enumerated() { _ = withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .intoTrash.delay(Double(n) * 0.09)) { away.insert(thing) } }
        guard await pause(0.55 + Double(things.count - 1) * 0.09) else { return }
        landed += 1
        if !reduceMotion { CatWebView.current?.play("hop") }
        withAnimation(.easeOut(duration: 0.25)) { isTold = true }
    }
    private func pause(_ seconds: Double) async -> Bool {
        if !reduceMotion { try? await Task.sleep(for: .seconds(seconds)) }
        return !Task.isCancelled
    }
}

/// Before the filters of AI and dev. Blue at first, with its name when there is room. Then only its icon, like the other buttons.
struct TourButton: View {
    let hasRoom: Bool
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spot = CGPoint.zero

    var body: some View {
        let isCalling = model.isTourCalling, isRinging = isCalling && !reduceMotion
        Button { model.tour = spot } label: {
            HStack(spacing: 6) { IconView(.info); if isCalling, hasRoom { Text("How it works") } }.padding(.horizontal, isCalling && hasRoom ? -3 : -5)
        }
        .buttonStyle(ActionButtonStyle(kind: isCalling ? .soft : .plain)).fixedSize()
        // Two rings, once a visit.
        .background {
            RoundedRectangle(cornerRadius: 8).stroke(Theme.accent, lineWidth: 1.5)
                .keyframeAnimator(initialValue: 1.0, trigger: model.tourCalls) { ring, t in ring.padding(t * -8).opacity(isRinging ? (1 - t) * 0.6 : 0) } keyframes: { _ in
                    LinearKeyframe(1.0, duration: 0.6)
                    MoveKeyframe(0.0); CubicKeyframe(1.0, duration: 1)
                    MoveKeyframe(0.0); CubicKeyframe(1.0, duration: 1)
                }
        }
        .help("How it works: what piles up, and what can go").accessibilityLabel("How it works: what piles up, and what can go")
        .onGeometryChange(for: CGPoint.self) { let frame = $0.frame(in: .global); return CGPoint(x: frame.midX, y: frame.midY) } action: { spot = $0; if model.tour != nil { model.tour = $0 } }
    }
}

/// The tour spreads from its button over the whole window, and goes back into it. Under it, the page stays as it was left.
struct Touring: ViewModifier {
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 1 is the whole window.
    @State private var t = 0.0
    /// The page is out of sight: its buttons would turn pale before.
    @State private var isWhole = false

    func body(content: Content) -> some View {
        content.disabled(isWhole).allowsHitTesting(model.tour == nil).accessibilityHidden(model.tour != nil)
            .overlay {
                if let origin = model.tour {
                    TourView(index: model.isTourSeen ? TourStep.all.count - 1 : 0, close: close).clipShape(Wave(t: reduceMotion ? 1 : t, origin: origin)).opacity(reduceMotion ? t : 1)
                        .accessibilityElement(children: .contain).accessibilityLabel("What can go from AI and dev").accessibilityAddTraits(.isModal).accessibilityAction(.escape, close)
                        .onAppear { withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .timingCurve(0.45, 0, 0.35, 1, duration: 0.6)) { t = 1 } completion: { if t == 1 { isWhole = true; model.endTourCall() } } }
                        // Another page may take its place without closing it.
                        .onDisappear { t = 0; isWhole = false }
                }
            }
    }
    private func close() {
        isWhole = false
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.45, 0, 0.35, 1, duration: 0.45)) { t = 0 } completion: { if t == 0 { model.tour = nil } }
    }

    private struct Wave: Shape {
        var t: Double
        let origin: CGPoint
        var animatableData: Double { get { t } set { t = newValue } }
        func path(in rect: CGRect) -> Path {
            let reach = LookChange.reach(from: origin, in: rect.size) * max(0, t)
            return Path(ellipseIn: CGRect(x: origin.x - reach, y: origin.y - reach, width: reach * 2, height: reach * 2))
        }
    }
}

/// Where things are: a project on the left, a conversation on the right, the copy between the two, and under each one what it makes.
struct TourSet: Equatable {
    static let words = 196.0
    let k: Double, card: CGSize, middle: Double, ground: Double, said: Double, button: Double
    private let top: Double, column: Double, row: Double
    init(size: CGSize) {
        let width = Double(size.width), height = Double(size.height), gap = 118.0, rows = 48.0
        // Around the map: the top, then the words, the buttons and the dots.
        let rest = 56 + 24 + Self.words + 34 + 64
        k = max(0.8, min(1.2, (height - rest - rows) / 236, (width - 80 - gap * 2) / 588))
        let w = 196 * k, h = 118 * k, tall = rest + rows + h * 2
        card = CGSize(width: w, height: h); middle = width / 2; column = w + gap; row = h + rows
        top = 56 + max(0, (height - tall) / 2) + h / 2; ground = top + row + h / 2 + 4
        said = ground + 20 + Self.words / 2; button = ground + 20 + Self.words + 17
    }
    var cat: CGPoint { CGPoint(x: middle, y: ground - 64 * k) }
    /// The top of the summary, in the middle of the room over the buttons. The cat stands on its first line.
    var sum: Double { 32 + max(0, (button - 17 - 24 - 32 - TourSum.size.height) / 2) }
    var sumCat: CGPoint { CGPoint(x: middle - 450 + TourSum.side / 2 - 10, y: sum + TourSum.ground - 64 * k) }
    func column(_ thing: TourThing) -> CGPoint {
        let n = Double(TourCase.things.firstIndex(of: thing) ?? 0)
        return CGPoint(x: middle - 450 + TourSum.side + TourSum.gap + n * (TourSum.column + TourSum.gap) + TourSum.column / 2, y: sum + TourSum.drawings)
    }
    /// Before the tour starts, all five are around the cat.
    func around(_ thing: TourThing) -> CGPoint {
        let turn = switch thing { case .build: -172.0; case .project: -131.0; case .copy: -90.0; case .talk: -49.0; case .temporary: -8.0 }
        return CGPoint(x: middle + cos(turn * .pi / 180) * 290 * k, y: ground - 64 * k + sin(turn * .pi / 180) * 145 * k)
    }
    func spot(_ thing: TourThing, isAlone: Bool = false) -> CGPoint {
        switch thing {
        case .project: CGPoint(x: middle - (isAlone ? 0 : column), y: top)
        case .copy: CGPoint(x: middle, y: top)
        case .talk: CGPoint(x: middle + column, y: top)
        case .build: CGPoint(x: middle - column, y: top + row)
        case .temporary: CGPoint(x: middle + column, y: top + row)
        }
    }
}
