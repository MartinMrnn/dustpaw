import SwiftUI

extension TourThing.Effect.Kind {
    var icon: Icon { switch self { case .stays: .circleCheckSolid; case .comesBack: .refresh; case .lost: .warningSolid } }
    var fill: Color { switch self { case .stays: Mood.Level.good.fill; case .comesBack: Theme.accent; case .lost: Mood.Level.warning.fill } }
    var ink: Color { switch self { case .stays: Mood.Level.good.ink; case .comesBack: Theme.accent; case .lost: Mood.Level.warning.ink } }
}

/// One of the three things to read: its icon, what it is about, the answer, then a line or two.
struct TourNote: View {
    let note: TourStep.Note
    var body: some View {
        let look = switch note.look {
        case .what(let icon): (icon: icon, fill: Theme.accent, ink: Theme.accent)
        case .why: (icon: Icon.question, fill: Theme.accent, ink: Theme.accent)
        case .life: (icon: Icon.cup, fill: Theme.secondary, ink: Theme.secondary)
        case .effect(let kind): (icon: kind.icon, fill: kind.fill, ink: kind.ink)
        }
        HStack(alignment: .top, spacing: 10) {
            IconView(look.icon).foregroundStyle(look.fill).frame(width: 32, height: 32).background(look.fill.opacity(0.13), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(note.label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(look.ink)
                Text(note.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                Text(strong: note.text).font(.system(size: 13.5)).foregroundStyle(Theme.secondary).lineSpacing(2).padding(.top, 1)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(12)
        // The example stands apart from the facts.
        .background(note.look == .life ? Theme.backdrop : .clear, in: .rect(cornerRadius: 14)).accessibilityElement(children: .combine)
    }
}
extension Text {
    /// The words between ** stand out, darker than the ones around them. What stays, comes back or is lost has its colour.
    init(strong markdown: String) {
        var text = (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
        for run in text.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            let word = String(text[run.range].characters)
            text[run.range].foregroundColor = TourThing.Effect.Kind.allCases.first { $0.rawValue.lowercased() == word }?.ink ?? Theme.text
        }
        self.init(text)
    }
}

/// One thing of the made-up project. Under its name: what it is, then what happened to it.
struct TourCard: View {
    let thing: TourThing, size: CGSize
    var effect: TourThing.Effect?
    /// The work is done: there are others like it, and nobody uses them.
    var isPiled = false
    /// The one the words are about.
    var isChosen = false
    /// Only its drawing, in the middle.
    var isBare = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            TourArt(thing: thing, side: side, isOver: effect?.kind == .lost && effect?.brief != TourThing.temporary.effects.talk.brief).offset(isBare ? middle : .zero)
            Spacer(minLength: 0)
            words.opacity(isBare ? 0 : 1)
        }
        .lineLimit(1).padding(12).frame(width: size.width, height: size.height, alignment: .leading)
        .overlay { shape.strokeBorder(isChosen ? Theme.accent : Theme.line, lineWidth: isChosen ? 1.5 : 1).opacity(isBare ? 0 : 1) }
        .background { shape.fill(Theme.raised).opacity(isBare ? 0 : 1).shadow(color: Theme.shadow.opacity(isChosen ? 0.16 : 0.07), radius: isChosen ? 14 : 5, y: isChosen ? 8 : 2) }
        // Under it: the arrows come from the top and the sides.
        .background { under(2); under(1) }
    }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 14) }
    @ViewBuilder private var words: some View {
        Text(thing.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.text)
        HStack(spacing: 4) {
            if let effect { IconView(effect.kind.icon).foregroundStyle(effect.kind.fill).scaleEffect(0.8).frame(width: 14, height: 14) }
            Text(line).font(.system(size: 11.5, weight: effect == nil && !isPiled ? .regular : .medium)).foregroundStyle(ink)
        }
        .frame(height: 15).id(line).transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .opacity.animation(.easeIn(duration: 0.08))))
    }
    private var ink: Color { effect?.kind.ink ?? (isPiled ? Theme.accent : Theme.secondary) }
    /// One of the others like it.
    private func under(_ n: Double) -> some View {
        let out: Double = isPiled ? n * 9 : 0, down: Double = isPiled ? n * 6 : 0
        return shape.fill(Theme.selection).overlay { shape.strokeBorder(Theme.accent.opacity(0.35)) }.padding(.horizontal, out).offset(y: down).opacity(isPiled ? 1 : 0)
    }

    private var side: Double { Double(size.height) / 2 }
    /// From its corner to the middle of the card.
    private var middle: CGSize {
        let x = (Double(size.width) - side * width) / 2 - 12, y = (Double(size.height) - side) / 2 - 12
        return CGSize(width: x, height: y)
    }
    /// Of its drawing, for a height of 1.
    private var width: Double { switch thing { case .project: 1; case .talk: 1.65; case .copy: 1.42; case .temporary: 1.58; case .build: 1.06 } }
    private var line: String { effect?.brief ?? (isPiled ? "No longer used" : thing.line) }
}

/// What is told comes in one after the other. There from the start, for its place.
struct TourTold: ViewModifier {
    let isOn: Bool, delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.opacity(isOn ? 1 : 0).offset(y: isOn || reduceMotion ? 0 : 10).animation(isOn ? .spring(duration: 0.45, bounce: 0.15).delay(reduceMotion ? 0 : delay) : nil, value: isOn).accessibilityHidden(!isOn)
    }
}

/// All of it at once: a line for what is finished, a column for each thing, and the colours of the tour. The drawings are the cards of the map.
struct TourSum: View {
    /// The verdicts come in once the drawings are in their place.
    let isTold: Bool
    static let size = CGSize(width: 900, height: 448), side = 196.0, gap = 8.0, column = (900 - 196 - 5 * 8) / 5.0
    /// The middle of the drawings, and the ground of the cat.
    static let drawings = 101.0, ground = 164.0

    var body: some View {
        VStack(spacing: Self.gap) {
            VStack(spacing: 4) {
                Text(TourStep.sum.chapter).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.secondary)
                Text(TourStep.sum.title).font(.system(size: 28, weight: .semibold)).tracking(-0.6).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                HStack(spacing: Self.gap) {
                    Color.clear.frame(width: Self.side, height: 1)
                    ForEach(TourCase.things, id: \.self) { Text($0.short).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.text).frame(width: Self.column) }
                }
                .accessibilityHidden(true)
            }
            .frame(height: 160)
            ForEach(Array(TourCase.allCases.enumerated()), id: \.offset) { n, one in
                HStack(spacing: Self.gap) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(one.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(one.text).font(.system(size: 13)).foregroundStyle(Theme.secondary).lineSpacing(1)
                    }
                    .padding(.trailing, 12).frame(width: Self.side, alignment: .leading).accessibilityElement(children: .combine)
                    .modifier(TourTold(isOn: isTold, delay: Double(n) * 0.45))
                    ForEach(Array(TourCase.things.enumerated()), id: \.element) { m, thing in
                        cell(one, thing).modifier(TourTold(isOn: isTold, delay: Double(n) * 0.45 + Double(m + 1) * 0.07))
                    }
                }
                .frame(height: 136)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private func cell(_ one: TourCase, _ thing: TourThing) -> some View {
        let verdict = one.verdict(thing), fill = verdict.kind?.fill ?? Theme.secondary
        return VStack(spacing: 3) {
            IconView(verdict.kind?.icon ?? .lockSolid).foregroundStyle(fill).frame(width: 32, height: 32).background(fill.opacity(verdict.kind == nil ? 0.1 : 0.16), in: .circle).padding(.bottom, 4)
            Text(verdict.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(verdict.kind?.ink ?? Theme.secondary)
            // Always two lines high: the verdicts stay on one line.
            Text(verdict.text).font(.system(size: 12.5)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).frame(height: 34, alignment: .top)
        }
        .padding(.horizontal, 8).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(verdict.kind == nil ? Theme.backdrop : fill.opacity(0.1), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .ignore).accessibilityLabel("\(one.title), \(thing.short)").accessibilityValue("\(verdict.title). \(verdict.text)")
    }
}

/// Folders as macOS draws them, and small drawings for what has no picture of its own.
private struct TourArt: View {
    let thing: TourThing, side: Double
    /// A conversation nobody can continue.
    let isOver: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch thing {
            case .project: folder
            case .copy:
                folder.opacity(0.3).offset(x: side * 0.42)
                folder.opacity(0.55).offset(x: side * 0.21)
                folder.overlay(alignment: .bottomTrailing) { OwnerMark(owner: .tool(.claude), size: side * 0.4).padding(2).background(Theme.raised, in: .rect(cornerRadius: side * 0.13)).offset(x: 4, y: 2) }
            case .build:
                box.offset(y: side * 0.5); box.offset(x: side * 0.56, y: side * 0.5); box.rotationEffect(.degrees(-7)).offset(x: side * 0.26)
            case .temporary:
                sheet(0.7, -9); sheet(0.9, 2).offset(x: side * 0.44); sheet(0.5, 11).offset(x: side * 0.9)
            case .talk: bubbles
            }
        }
        .frame(width: side * 1.9, height: side, alignment: .topLeading).accessibilityHidden(true)
    }

    private var folder: some View { FolderPicture(room: .code).frame(width: side, height: side) }
    private var box: some View {
        RoundedRectangle(cornerRadius: side * 0.12).fill(Theme.selection).overlay { RoundedRectangle(cornerRadius: side * 0.12).strokeBorder(Theme.accent.opacity(0.35)) }
            .overlay { IconView(.box, size: side * 0.3).foregroundStyle(Theme.accent) }.frame(width: side * 0.5, height: side * 0.47)
    }
    private func sheet(_ last: Double, _ angle: Double) -> some View {
        RoundedRectangle(cornerRadius: side * 0.08).fill(Theme.raised).overlay { RoundedRectangle(cornerRadius: side * 0.08).strokeBorder(Theme.edge) }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: side * 0.09) { ForEach([1, 0.8, last], id: \.self) { Capsule().fill(Theme.edge).frame(width: side * 0.4 * $0, height: 2) } }.padding(side * 0.14)
            }
            .shadow(color: Theme.shadow.opacity(0.08), radius: 2, y: 1)
            .frame(width: side * 0.68, height: side * 0.86).rotationEffect(.degrees(angle)).offset(y: side * 0.06)
    }
    private var bubbles: some View {
        VStack(alignment: .leading, spacing: side * 0.12) {
            Capsule().fill(isOver ? Theme.track : Theme.solid).frame(width: side * 1.05, height: side * 0.36)
                .overlay(alignment: .leading) { Capsule().fill(.white.opacity(0.8)).frame(width: side * 0.66, height: 2.5).padding(.leading, side * 0.19) }
                .padding(.leading, side * 0.6)
            HStack(spacing: side * 0.11) {
                ForEach(0..<3, id: \.self) { n in
                    // Somebody is writing, until nobody can.
                    Circle().fill(Theme.secondary).frame(width: side * 0.1, height: side * 0.1)
                        .phaseAnimator(isOver || reduceMotion ? [0.0] : [0.0, 1.0]) { dot, up in dot.offset(y: up * -2.5).opacity(isOver ? 0.35 : 0.5 + up * 0.5) } animation: { _ in .easeInOut(duration: 0.5).delay(Double(n) * 0.12) }
                }
            }
            .frame(width: side * 0.78, height: side * 0.46).background(Theme.track, in: .capsule)
        }
    }
}

/// Where a thing was, for as long as it is away.
struct TourGhost: View {
    let thing: TourThing, size: CGSize
    var body: some View {
        // The cards that would say it are gone themselves.
        let own = thing == .project ? thing.effects.project : thing == .talk ? thing.effects.talk : nil
        VStack(spacing: 3) {
            IconView(own?.kind == .comesBack ? .cloud : .trash).foregroundStyle(own?.kind == .comesBack ? Theme.accent : Theme.secondary)
            Text(thing.name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.secondary)
            Text(own?.brief ?? "In the Trash").font(.system(size: 11.5, weight: .medium)).foregroundStyle(own?.kind.ink ?? Theme.secondary)
        }
        .frame(width: size.width, height: size.height)
        .background { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.edge, style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])) }.accessibilityHidden(true)
    }
}

extension Animation {
    /// Into the Trash: slow to leave, quick to fall.
    static let intoTrash = Animation.timingCurve(0.45, 0.05, 0.6, 0.95, duration: 0.55)
}

/// From its place to the Trash, along an arc: 0 is home, 1 is in the Trash. Just under 0, a spring goes a little past its place.
struct TourFlight: ViewModifier, Animatable {
    var t: Double
    /// The Trash, from its place.
    let to: CGSize, isCalm: Bool
    var animatableData: Double { get { t } set { t = newValue } }
    func body(content: Content) -> some View {
        let far = min(1, t), back = 1 - far, small = max(0, far)
        let width = Double(to.width), height = Double(to.height), top = min(0, height) - 70
        let x = far * width, y = 2 * back * far * top + far * far * height
        content
            .scaleEffect(isCalm ? 1 : 1 - 0.86 * small * small)
            .rotationEffect(.degrees(isCalm ? 0 : small * (to.width < 0 ? -14 : 14)))
            .offset(x: isCalm ? 0 : x, y: isCalm ? 0 : y)
            .opacity(isCalm ? back : min(1, back * 9))
    }
}

/// What one thing is to the other, from who makes it: an arrow, with its words. It draws itself, and goes with the thing.
struct TourLink: View {
    let from: CGPoint, to: CGPoint, words: String, isOn: Bool
    /// The words of the step are about it.
    var isChosen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isAcross = abs(to.x - from.x) > abs(to.y - from.y), way = isAcross ? (to.x > from.x ? 0.0 : 180.0) : 90.0
        let ink = isChosen ? Theme.accent : Theme.secondary, line = isChosen ? Theme.accent : Theme.edge
        ZStack(alignment: .topLeading) {
            Path { $0.move(to: from); $0.addLine(to: to) }.trim(from: 0, to: isOn || reduceMotion ? 1 : 0).stroke(line, style: StrokeStyle(lineWidth: 1.5, lineCap: .round)).opacity(isOn || !reduceMotion ? 1 : 0)
                .animation(isOn ? .easeOut(duration: 0.4).delay(0.4) : .easeIn(duration: 0.15), value: isOn)
            // Drawn pointing right, then turned.
            Path { $0.move(to: CGPoint(x: -6, y: -4.5)); $0.addLine(to: .zero); $0.addLine(to: CGPoint(x: -6, y: 4.5)) }
                .applying(CGAffineTransform(translationX: to.x, y: to.y).rotated(by: way * .pi / 180))
                .stroke(line, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)).modifier(late(0.75))
            Text(words).font(.system(size: 12, weight: .medium)).foregroundStyle(ink).fixedSize()
                .frame(width: 0, height: 0, alignment: isAcross ? .bottom : .leading)
                .position(x: (from.x + to.x) / 2 + (isAcross ? 0 : 10), y: (from.y + to.y) / 2 - (isAcross ? 6 : 0)).modifier(late(0.6))
        }
        .animation(.easeOut(duration: 0.25), value: isChosen).allowsHitTesting(false).accessibilityHidden(true)
    }
    private func late(_ delay: Double) -> Fade { Fade(isOn: isOn, delay: reduceMotion ? 0 : delay) }
    private struct Fade: ViewModifier {
        let isOn: Bool, delay: Double
        func body(content: Content) -> some View { content.opacity(isOn ? 1 : 0).animation(isOn ? .easeOut(duration: 0.25).delay(delay) : .easeIn(duration: 0.12), value: isOn) }
    }
}

/// The Trash of the Mac. It opens up for what comes near, and takes it with a little dust.
struct TourBin: View {
    let count: Int, side: Double
    /// One more each time something lands.
    let landed: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private struct Squash { var x = 1.0, y = 1.0 }

    var body: some View {
        ZStack {
            picture(NSImage.trashEmptyName); picture(NSImage.trashFullName).opacity(count > 0 ? 1 : 0)
        }
        .frame(width: side, height: side)
        .keyframeAnimator(initialValue: Squash(), trigger: reduceMotion ? 0 : landed) { view, now in view.scaleEffect(x: now.x, y: now.y, anchor: .bottom) } keyframes: { _ in
            KeyframeTrack(\.x) { CubicKeyframe(1.12, duration: 0.09); SpringKeyframe(1, duration: 0.45, spring: .init(duration: 0.35, bounce: 0.5)) }
            KeyframeTrack(\.y) { CubicKeyframe(0.84, duration: 0.09); SpringKeyframe(1, duration: 0.45, spring: .init(duration: 0.35, bounce: 0.5)) }
        }
        .background(alignment: .top) { if !reduceMotion { Dust(landed: landed).offset(y: side * 0.1) } }
        .background(alignment: .bottom) { GroundShadow(cat: side * 1.1) }
        .overlay(alignment: .topTrailing) {
            Text("\(max(1, count))").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.white).contentTransition(.numericText(value: Double(count)))
                .frame(width: 22, height: 22).background(Theme.solid, in: .circle).scaleEffect(count > 0 ? 1 : 0.3).opacity(count > 0 ? 1 : 0)
                .offset(x: 4, y: -2).animation(.spring(duration: 0.35, bounce: 0.4), value: count)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Trash").accessibilityValue(count == 0 ? "Empty" : Dustpaw.count(count, "thing"))
    }
    private func picture(_ name: NSImage.Name) -> some View { Image(nsImage: NSImage(named: name) ?? NSImage()).resizable().interpolation(.high) }

    private struct Dust: View {
        let landed: Int
        var body: some View {
            ZStack {
                ForEach(0..<7, id: \.self) { n in
                    let angle = (-165 + Double(n) * 25) * Double.pi / 180, reach = n % 2 == 0 ? 46.0 : 34.0
                    Circle().fill(Theme.secondary).frame(width: n % 2 == 0 ? 5 : 3.5)
                        .keyframeAnimator(initialValue: 1.0, trigger: landed) { dot, t in dot.offset(x: cos(angle) * reach * t, y: sin(angle) * reach * t).opacity((1 - t) * 0.7) } keyframes: { _ in
                            MoveKeyframe(0.0); CubicKeyframe(1.0, duration: 0.55)
                        }
                }
            }
            .frame(width: 1, height: 1).accessibilityHidden(true)
        }
    }
}

/// The cat next to the Trash. Its eyes follow what goes.
struct TourCat: View {
    let height: Double, act: Mood.Act
    var body: some View {
        CatView(act: act).frame(width: height * 1.1, height: height)
            .contentShape(.rect).onTapGesture { CatWebView.current?.play("hop") }
            .background(alignment: .bottom) { GroundShadow(cat: height) }.background { DotHalo(scale: height / 154) }.accessibilityHidden(true)
    }
}
