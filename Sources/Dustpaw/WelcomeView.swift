import SwiftUI

/// The first minute. One cat goes through all the pages, and what comes out of it becomes the blocks of the app.
struct WelcomeView: View {
    @Environment(Welcome.self) private var welcome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the six kinds of files are.
    @State private var spread = KindsArt.Spread.inside
    /// How far two fingers pull the page: 1 is the next one.
    @State private var pull = 0.0

    var body: some View {
        GeometryReader { geo in
            let set = WelcomeSet(size: geo.size), page = welcome.page
            ZStack(alignment: .topLeading) {
                Color.white
                cat(set, page)
                ZStack(alignment: .topLeading) {
                    KindsArt(spread: $spread, isHere: page == .files, set: set)
                    ForEach(welcome.pages, id: \.self) { one in
                        let way = way(one)
                        art(one, set, isHere: way == 0).frame(width: 520 * set.k, height: 300 * set.k).modifier(Turn(way: way, delay: 0))
                            .position(x: set.art.midX, y: set.art.midY)
                        words(one, set).modifier(Turn(way: way, delay: 0.04))
                            .position(x: geo.size.width / 2, y: set.art.maxY + 40 + WelcomeSet.words / 2)
                    }
                }
                .offset(x: reduceMotion ? 0 : pull * -60).opacity(1 - abs(pull) * 0.4)
                buttons.position(x: geo.size.width / 2, y: set.button)
                if welcome.pages.count > 1 {
                    PageDots(names: welcome.pages.map(\.rawValue), index: welcome.index, go: go).allowsHitTesting(!welcome.isAsking && !welcome.isAnswered)
                        .position(x: geo.size.width / 2, y: set.button + 50)
                }
            }
            .overlay(alignment: .topTrailing) {
                Button("Skip") { go(welcome.pages.count - 1) }.buttonStyle(.plain).font(Theme.label).foregroundStyle(Theme.secondary)
                    .padding(20).contentShape(.rect).opacity(page == .folders ? 0 : 1).disabled(page == .folders).accessibilityHidden(page == .folders)
            }
        }
        .background { keys }
        .modifier(SwipesBack { welcome.index > 0 && !welcome.isAsking && !welcome.isAnswered } move: { pull = -$0 } end: { swiped($0 ? -1 : 0) })
        .modifier(SwipesBack(isForward: true) { welcome.index < welcome.pages.count - 1 } move: { pull = $0 } end: { swiped($0 ? 1 : 0) })
        .task(id: welcome.page) { await play(welcome.page) }
        .onDisappear { CatWebView.current?.prey = nil }
    }

    // MARK: from page to page

    /// Before this page, on it, or after.
    private func way(_ page: Welcome.Page) -> Int { ((welcome.pages.firstIndex(of: page) ?? 0) - welcome.index).signum() }
    private func go(_ to: Int) {
        guard to != welcome.index else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.18)) { welcome.go(to) }
        if !reduceMotion { CatWebView.current?.play("hop") }
    }
    private func swiped(_ by: Int) {
        withAnimation(.spring(duration: 0.35, bounce: 0)) { pull = 0 }
        go(welcome.index + by)
    }
    /// The files come out of the cat, stand in blocks, then find their places.
    private func play(_ page: Welcome.Page) async {
        func after(_ seconds: Double, _ next: KindsArt.Spread) async {
            if !reduceMotion { try? await Task.sleep(for: .seconds(seconds)) }
            if !Task.isCancelled { spread = next }
        }
        switch page {
        case .hello:
            // The cat first.
            if spread == .inside { await after(0.9, .around); if !Task.isCancelled, !reduceMotion { CatWebView.current?.play("hop") } } else { spread = .around }
        case .files:
            spread = .kinds
            await after(2.2, .places)
        default: spread = .gone
        }
    }

    // MARK: what is on it

    private func cat(_ set: WelcomeSet, _ page: Welcome.Page) -> some View {
        let isAlone = page == .hello, height = (isAlone ? 290 : 176) * set.k
        let act: Mood.Act = page != .folders ? .clean : welcome.isAnswered ? .cheering : .asking
        return CatView(act: act).frame(width: height * 1.1, height: height)
            .contentShape(.rect).onTapGesture { CatWebView.current?.play("hop") }
            .background(alignment: .bottom) { GroundShadow(cat: height) }
            .background { DotHalo(scale: height / 154) }
            .position(x: isAlone ? set.size.width / 2 : set.art.minX - 105 * set.k, y: set.art.maxY - height / 2 + (isAlone ? 0 : 8 * set.k))
            .accessibilityHidden(true)
    }

    @ViewBuilder private func art(_ page: Welcome.Page, _ set: WelcomeSet, isHere: Bool) -> some View {
        switch page {
        case .hello, .files: Color.clear
        case .dev: CopiesArt(isHere: isHere, k: set.k)
        case .calendar: MonthArt(isHere: isHere, k: set.k)
        case .folders: DoorsView(doors: welcome.doors)
        }
    }

    private func words(_ page: Welcome.Page, _ set: WelcomeSet) -> some View {
        let words = said(page)
        return VStack(spacing: 10) {
            Text(words.title).font(.system(size: 34, weight: .semibold)).tracking(-0.9).lineLimit(1).contentTransition(.opacity).accessibilityAddTraits(.isHeader)
            Text(words.line).font(.system(size: 15)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).lineSpacing(2).contentTransition(.opacity)
        }
        .frame(width: 600, height: WelcomeSet.words, alignment: .top)
    }
    private func said(_ page: Welcome.Page) -> (title: String, line: String) {
        switch page {
        case .hello: return ("Meet Dustpaw.", "See what fills your Mac, and choose what goes.")
        case .files: return ("What do you keep, and where?", "Files shows it by kind, or by place.\nBlue is what you have not opened for a year.")
        case .dev: return ("What did your tools leave behind?", "AI and dev finds the copies, the build files and the tools\nthat nobody uses any more.")
        case .calendar: return ("When did it all come?", "Calendar puts each thing on the day it arrived.")
        case .folders:
            if welcome.isAnswered { return ("All set.", welcome.doors.contains(.closed) ? "Dustpaw leaves the others alone. You can change it in\nSystem Settings, Privacy & Security, Files and Folders." : "Your files are being read. The rest is up to you.") }
            if welcome.isUpdate { return ("Dustpaw is up to date.", "For macOS, a new version is a new app:\nit asks about your folders again.") }
            return ("May Dustpaw look in here?", "macOS asks once for each folder.\nNothing is deleted without you.")
        }
    }

    /// The first one stays where it is from page to page.
    private var buttons: some View {
        let isLast = welcome.page == .folders
        return Button(isLast ? welcome.isAnswered ? "Open Dustpaw" : welcome.isAsking ? "macOS is asking…" : "Look into them" : "Continue") { next() }
            .buttonStyle(ActionButtonStyle(kind: .primary)).frame(width: 168).keyboardShortcut(.defaultAction).disabled(welcome.isAsking)
            .overlay(alignment: .leading) {
                let isShown = isLast && !welcome.isAsking && !welcome.isAnswered
                Button("Not now") { withAnimation(.easeOut(duration: 0.3)) { welcome.notNow() } }.buttonStyle(ActionButtonStyle()).frame(width: 96).keyboardShortcut(.cancelAction)
                    .offset(x: -104).opacity(isShown ? 1 : 0).disabled(!isShown).accessibilityHidden(!isShown)
            }
            .animation(.easeOut(duration: 0.2), value: isLast)
    }
    private func next() {
        guard welcome.page == .folders else { return go(welcome.index + 1) }
        guard !welcome.isAnswered else { return withAnimation(.easeOut(duration: 0.3)) { welcome.end() } }
        Task {
            await welcome.ask()
            AccessibilityNotification.Announcement("\(said(.folders).title) \(said(.folders).line)").post()
            if !reduceMotion { CatWebView.current?.play("hop") }
            // It comes back with each update: no more clicks than needed.
            if welcome.isUpdate, !welcome.doors.contains(.closed) { try? await Task.sleep(for: .seconds(1.4)); withAnimation(.easeOut(duration: 0.3)) { welcome.end() } }
        }
    }
    /// The arrows turn the pages, and ⌘[ as everywhere.
    private var keys: some View {
        ZStack {
            Button("Back") { go(welcome.index - 1) }.keyboardShortcut("[", modifiers: .command)
            Button("Back") { go(welcome.index - 1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("Next") { go(welcome.index + 1) }.keyboardShortcut(.rightArrow, modifiers: [])
        }
        .opacity(0).accessibilityHidden(true)
    }
}

/// Where things are, in the window. The art is 520 by 300, times `k`, with the cat at its left.
struct WelcomeSet: Equatable {
    let size: CGSize, k: Double, art: CGRect
    /// A title and two lines.
    static let words = 96.0
    /// The middle of it.
    var button: Double { art.maxY + 40 + Self.words + 32 }
    init(size: CGSize) {
        let width = Double(size.width), height = Double(size.height)
        k = max(0.78, min(1.35, (height - 300) / 470, (width - 120) / 740))
        // Under the art: the words, the button and the dots.
        let top = max(56, (height - 300 * k - 226) / 2 + 6)
        (self.size, art) = (size, CGRect(x: width / 2 - 165 * k, y: top, width: 520 * k, height: 300 * k))
    }
}

/// Comes in from one side, leaves by the other, faster.
private struct Turn: ViewModifier {
    let way: Int, delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.offset(x: reduceMotion ? 0 : Double(way) * 64).opacity(way == 0 ? 1 : 0)
            .animation(way == 0 ? .spring(duration: 0.5, bounce: 0.1).delay(0.1 + delay) : .easeIn(duration: 0.15), value: way)
            .allowsHitTesting(way == 0).accessibilityHidden(way != 0)
    }
}

/// Which page this is, among how many. macOS has none: the page style of TabView is for iOS.
struct PageDots: View {
    let names: [String]
    let index: Int
    let go: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(names.indices, id: \.self) { n in
                let isHere = n == index
                Button { go(n) } label: {
                    Capsule().fill(isHere ? Theme.accent : Theme.edge).frame(width: isHere ? 26 : 8, height: 8).padding(.horizontal, 4).padding(.vertical, 10).contentShape(.rect)
                }
                .buttonStyle(.plain).help(names[n]).accessibilityLabel(names[n]).accessibilityAddTraits(isHere ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Page \(index + 1) of \(names.count)")
    }
}

// MARK: Files

/// Six kinds of files: around the cat, then in blocks, then where they are on the Mac.
private struct KindsArt: View {
    enum Spread { case inside, around, kinds, places, gone }
    private struct Kind { let icon: Icon, name: String, place: String, height: Double, unused: Double, spot: CGRect, angle: Double }
    private static let all: [Kind] = [
        Kind(icon: .video, name: "Videos", place: "Movies", height: 290, unused: 0.62, spot: CGRect(x: 10, y: 30, width: 160, height: 150), angle: 152),
        Kind(icon: .photo, name: "Photos", place: "Pictures", height: 232, unused: 0.36, spot: CGRect(x: 178, y: 109, width: 180, height: 71), angle: 28),
        Kind(icon: .document, name: "Documents", place: "Documents", height: 186, unused: 0.5, spot: CGRect(x: 348, y: 30, width: 162, height: 71), angle: 196),
        Kind(icon: .appWindow, name: "Apps", place: "Applications", height: 150, unused: 0.3, spot: CGRect(x: 178, y: 30, width: 162, height: 71), angle: -16),
        Kind(icon: .music, name: "Music", place: "Music", height: 112, unused: 0.4, spot: CGRect(x: 366, y: 109, width: 144, height: 71), angle: 112),
        Kind(icon: .folder, name: "Hidden", place: "App data", height: 136, unused: 0, spot: CGRect(x: 10, y: 226, width: 190, height: 64), angle: 68)
    ]
    @Binding var spread: Spread
    let isHere: Bool
    let set: WelcomeSet
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isPlaces = spread == .places
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                zone(CGRect(x: 0, y: 0, width: 520, height: 190), Color(hex: 0xE6EFFC), "What the Finder shows", Theme.text)
                zone(CGRect(x: 0, y: 198, width: 520, height: 102), Color(hex: 0x1F2730), "What stays hidden", .white)
                door("AI and dev →", x: 210); door("Clean →", x: 364)
            }
            .opacity(isPlaces ? 1 : 0).animation(isPlaces ? .easeOut(duration: 0.3).delay(0.1) : .easeIn(duration: 0.15), value: isPlaces)
            ForEach(Self.all.indices, id: \.self) { n in tile(n) }
            Choice(options: [(false, "By kind"), (true, "By place")], chosen: Binding { isPlaces } set: { spread = $0 ? .places : .kinds })
                .fixedSize().position(x: set.art.midX, y: set.art.minY - 30)
                .opacity(isHere ? 1 : 0).animation(.easeOut(duration: 0.2), value: isHere)
        }
        .allowsHitTesting(isHere).accessibilityHidden(true)
    }

    private func tile(_ n: Int) -> some View {
        let kind = Self.all[n], frame = frame(n), isBlock = spread != .around && spread != .inside, isPlace = spread == .places || spread == .gone, isDark = isPlace && n == 5
        let head = 38.0, isSeen = spread != .inside && spread != .gone
        let shape = RoundedRectangle(cornerRadius: isBlock ? 9 : 12)
        return ZStack(alignment: .topLeading) {
            isDark ? Color(hex: 0x303A46) : isBlock && !isPlace ? Theme.backdrop : .white
            Rectangle().fill(Theme.accent).frame(height: isBlock ? max(0, frame.height - (isPlace ? head : 66)) * kind.unused : 0).frame(maxHeight: .infinity, alignment: .bottom)
            IconView(kind.icon).foregroundStyle(isDark ? .white : Theme.accent)
                .offset(x: isBlock ? isPlace ? 10 : 8 : (frame.width - 20) / 2, y: isBlock ? 10 : (frame.height - 20) / 2)
            ZStack(alignment: .topLeading) {
                Text(kind.name).opacity(isPlace ? 0 : 1)
                Text(kind.place).opacity(isPlace ? 1 : 0)
            }
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(isDark ? .white : Theme.text).lineLimit(1).minimumScaleFactor(0.75)
            .frame(width: max(0, frame.width - (isPlace ? 40 : 12)), alignment: .leading).offset(x: isPlace ? 36 : 8, y: isPlace ? 12 : 38).opacity(isBlock ? 1 : 0)
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading).clipShape(shape)
        .background { shape.fill(.white).shadow(color: Theme.text.opacity(isBlock ? 0 : 0.14), radius: 5, y: 2) }
        .modifier(Floats(isOn: spread == .around && !reduceMotion, seconds: 2.1 + Double(n) * 0.17))
        .scaleEffect(spread == .inside ? 0.5 : 1).opacity(isSeen ? 1 : 0)
        .position(x: frame.midX, y: frame.midY)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : isSeen ? .spring(duration: 0.6, bounce: 0.22).delay(Double(n) * 0.045) : .easeIn(duration: 0.15), value: spread)
    }

    private func frame(_ n: Int) -> CGRect {
        let k = set.k, kind = Self.all[n], art = set.art
        func inside(_ r: CGRect) -> CGRect { CGRect(x: art.minX + r.minX * k, y: art.minY + r.minY * k, width: r.width * k, height: r.height * k) }
        switch spread {
        case .inside, .around:
            // The ring things turn on, when Dustpaw scans.
            let side = 48 * k, center = CGPoint(x: set.size.width / 2, y: art.midY + 26 * k), angle = kind.angle * .pi / 180, isOut = spread == .around
            let x = isOut ? 268 * k * cos(angle) : 0, y = isOut ? 104 * k * sin(angle) : 0
            return CGRect(x: center.x + x - side / 2, y: center.y + y - side / 2, width: side, height: side)
        case .kinds: return inside(CGRect(x: Double(n) * 88, y: 300 - kind.height, width: 80, height: kind.height))
        case .places: return inside(kind.spot)
        case .gone: return inside(kind.spot.offsetBy(dx: reduceMotion ? 0 : -64, dy: 0))
        }
    }
    private func zone(_ r: CGRect, _ color: Color, _ title: String, _ ink: Color) -> some View {
        RoundedRectangle(cornerRadius: 13).fill(color)
            .overlay(alignment: .topLeading) { Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(ink).padding(.leading, 12).padding(.top, 8 * set.k) }
            .frame(width: r.width * set.k, height: r.height * set.k).offset(x: set.art.minX + r.minX * set.k, y: set.art.minY + r.minY * set.k)
    }
    private func door(_ name: String, x: Double) -> some View {
        RoundedRectangle(cornerRadius: 9).strokeBorder(Color(hex: 0x66717D), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .overlay { Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(Color(hex: 0x9CC7FF)) }
            .frame(width: 146 * set.k, height: 64 * set.k).offset(x: set.art.minX + x * set.k, y: set.art.minY + 226 * set.k)
    }
}

/// Up and down, a little, each in its own time.
private struct Floats: ViewModifier {
    let isOn: Bool, seconds: Double
    func body(content: Content) -> some View {
        content.phaseAnimator(isOn ? [0.0, -5.0] : [0.0]) { view, up in view.offset(y: up) } animation: { _ in .easeInOut(duration: seconds) }
    }
}

// MARK: AI and dev

/// One project, and the copies that came out of it. Then nobody uses them.
private struct CopiesArt: View {
    let isHere: Bool, k: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0
    private static let copies: [(name: String, tool: Tool)] = [("checkout", .claude), ("search", .codex), ("photos", .claude), ("login", .claude), ("prices", .cursor), ("speed", .claude), ("cart", .codex), ("emails", .claude)]

    var body: some View {
        let w = 164 * k, h = 91 * k, gap = 14 * k
        ZStack {
            ForEach(Self.copies.indices, id: \.self) { n in
                // Around the middle one.
                let cell = n < 4 ? n : n + 1, x = Double(cell % 3 - 1) * (w + gap), y = Double(cell / 3 - 1) * (h + gap)
                let isOut = step > 0, isLeft = step > 1
                card(Self.copies[n].name, isLeft ? "No longer used" : "A copy", isBlue: isLeft) { OwnerMark(owner: .tool(Self.copies[n].tool), size: 22) }
                    .frame(width: w, height: h).animation(.easeOut(duration: 0.25).delay(reduceMotion ? 0 : Double(n) * 0.06), value: step)
                    .scaleEffect(isOut ? 1 : 0.9).opacity(isOut ? 1 : 0).offset(x: isOut ? x : 0, y: isOut ? y : 0)
                    .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.22).delay(Double(n) * 0.05), value: isOut)
            }
            card("shop-app", "You work on it", isBlue: false) { IconView(.folderGit).foregroundStyle(Theme.accent) }.frame(width: w, height: h)
                .background { RoundedRectangle(cornerRadius: 10).fill(.white).shadow(color: Theme.text.opacity(0.14), radius: 6, y: 2) }
        }
        .task(id: isHere) {
            // Once out of sight, not on the way out.
            guard isHere else { try? await Task.sleep(for: .seconds(0.3)); if !Task.isCancelled { step = 0 }; return }
            for (next, pause) in [(1, 0.5), (2, 1.5)] {
                if !reduceMotion { try? await Task.sleep(for: .seconds(pause)) }
                if Task.isCancelled { return }
                step = max(step, next)
            }
        }
    }

    private func card(_ name: String, _ line: String, isBlue: Bool, @ViewBuilder _ mark: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return VStack(alignment: .leading, spacing: 1) {
            mark().frame(width: 22, height: 22)
            Spacer(minLength: 0)
            Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(isBlue ? .white : Theme.text)
            Text(line).font(.system(size: 11.5)).foregroundStyle(isBlue ? .white : Theme.secondary).contentTransition(.opacity)
        }
        .lineLimit(1).padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(isBlue ? Theme.accent : .white, in: shape).overlay { shape.strokeBorder(isBlue ? .clear : Theme.line) }
    }
}

// MARK: Calendar

/// A month comes in like a wave, fills up, and one day has something to say.
private struct MonthArt: View {
    let isHere: Bool, k: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0
    /// How full each day is.
    private static let days: [Int: Double] = [3: 0.14, 6: 0.3, 9: 0.5, 13: 0.16, 14: 0.24, 17: 0.34, 21: 0.62, 22: 1, 23: 0.44, 26: 0.2, 28: 0.12]
    private static let chosen = 22

    var body: some View {
        let w = 66 * k, h = 52 * k, gap = 9 * k
        ZStack(alignment: .topLeading) {
            ForEach(1..<32, id: \.self) { day in
                // The first is a Tuesday.
                let column = day % 7, row = day / 7
                cell(day, w, h).offset(x: Double(column) * (w + gap), y: Double(row) * (h + gap))
                    .scaleEffect(step > 0 || reduceMotion ? 1 : 0.92).opacity(step > 0 ? 1 : 0)
                    .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.2).delay(Double(column + row) * 0.03), value: step > 0)
            }
            HStack(spacing: 8) {
                OwnerMark(owner: .tool(.claude), size: 22)
                VStack(alignment: .leading, spacing: 0) { Text("Tuesday 22").font(.system(size: 12.5, weight: .semibold)); Text("8 copies of shop-app").font(.system(size: 11.5)).foregroundStyle(Theme.secondary) }
            }
            .fixedSize().padding(.horizontal, 12).padding(.vertical, 8)
            .background { RoundedRectangle(cornerRadius: 10).fill(.white).shadow(color: Theme.text.opacity(0.18), radius: 9, y: 3) }
            .scaleEffect(step > 2 || reduceMotion ? 1 : 0.95, anchor: .bottomLeading).opacity(step > 2 ? 1 : 0)
            .offset(x: w + gap - 4, y: 3 * (h + gap) - 50)
            .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.25), value: step)
        }
        .frame(width: 520 * k, height: 300 * k, alignment: .topLeading)
        .task(id: isHere) {
            // Once out of sight, not on the way out.
            guard isHere else { try? await Task.sleep(for: .seconds(0.3)); if !Task.isCancelled { step = 0 }; return }
            for (next, pause) in [(1, 0.15), (2, 0.55), (3, 0.9)] {
                if !reduceMotion { try? await Task.sleep(for: .seconds(pause)) }
                if Task.isCancelled { return }
                step = max(step, next)
            }
        }
    }

    private func cell(_ day: Int, _ w: Double, _ h: Double) -> some View {
        let isChosen = day == Self.chosen && step > 2, shape = RoundedRectangle(cornerRadius: 8), full = Self.days[day] ?? 0
        return ZStack(alignment: .topLeading) {
            Theme.backdrop
            Rectangle().fill(Theme.accent).frame(height: step > 1 ? (h - 22) * full : 0).frame(maxHeight: .infinity, alignment: .bottom)
                .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.1).delay(Double(day) * 0.012), value: step > 1)
            Text("\(day)").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.text).padding(.leading, 7).padding(.top, 4)
        }
        .frame(width: w, height: h).clipShape(shape)
        .overlay { shape.inset(by: -2.5).stroke(Theme.accent, lineWidth: 2).opacity(isChosen ? 1 : 0) }
    }
}

// MARK: the folders

/// The three macOS asks about, and what it was told.
private struct DoorsView: View {
    let doors: [Welcome.Door]
    private static let rooms: [(room: Room, line: String)] = [(.desktop, "What is on your desktop."), (.documents, "What you write and keep."), (.downloads, "What you saved from the web.")]

    var body: some View {
        VStack(spacing: 10) {
            ForEach(Self.rooms.indices, id: \.self) { n in
                let door = doors[n], isAsking = door == .asking, shape = RoundedRectangle(cornerRadius: 12)
                HStack(spacing: 14) {
                    FolderPicture(room: Self.rooms[n].room).frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Self.rooms[n].room.rawValue).font(Theme.title)
                        Text(Self.rooms[n].line).font(Theme.body).foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 0)
                    answer(door)
                }
                .padding(.horizontal, 16).frame(width: 440, height: 70)
                .background(isAsking ? Theme.selection : .white, in: shape).overlay { shape.strokeBorder(isAsking ? Theme.accent : Theme.line) }
                .accessibilityElement(children: .combine)
            }
        }
        .animation(.easeOut(duration: 0.2), value: doors)
    }

    @ViewBuilder private func answer(_ door: Welcome.Door) -> some View {
        switch door {
        case .next: EmptyView()
        case .asking: HStack(spacing: 7) { ProgressView().controlSize(.small); Text("macOS is asking…").font(Theme.label).foregroundStyle(Theme.accent) }.transition(.opacity)
        case .open:
            HStack(spacing: 6) { IconView(.circleCheckSolid).foregroundStyle(Mood.Level.good.fill); Text("Allowed").font(Theme.label) }.transition(.opacity.combined(with: .scale(scale: 0.95)))
        case .closed: Text("Not allowed").font(Theme.label).foregroundStyle(Theme.secondary).transition(.opacity)
        }
    }
}
