import SwiftUI

/// The first minute. One cat goes through all the pages, and what comes out of it becomes the blocks of the app.
struct WelcomeView: View {
    @Environment(Welcome.self) private var welcome
    @Environment(Keeper.self) private var keeper
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the six kinds of files are.
    @State private var spread = KindsArt.Spread.inside
    /// How far two fingers pull the page: 1 is the next one.
    @State private var pull = 0.0

    var body: some View {
        GeometryReader { geo in
            let set = WelcomeSet(size: geo.size, doors: welcome.gates.count, isAlone: welcome.pages.count == 1), page = welcome.page
            ZStack(alignment: .topLeading) {
                Theme.background
                cat(set, page)
                ZStack(alignment: .topLeading) {
                    KindsArt(spread: $spread, isHere: page == .files, set: set)
                    ForEach(welcome.pages, id: \.self) { one in
                        let way = way(one)
                        // The last page is one column: the words, then the folders.
                        art(one, set, isHere: way == 0).frame(width: 520 * set.k, height: 300 * set.k).modifier(Turn(way: way, delay: 0))
                            .position(x: one == .folders ? geo.size.width / 2 : set.art.midX, y: one == .folders ? set.list : set.art.midY)
                        words(one, set).modifier(Turn(way: way, delay: 0.04))
                            .position(x: geo.size.width / 2, y: one == .folders ? set.said : set.art.maxY + 40 + WelcomeSet.words / 2)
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
                Button("Skip") { if welcome.isReplay { close() } else { go(welcome.pages.count - 1) } }.keyboardShortcut(welcome.isReplay ? .cancelAction : nil).buttonStyle(.plain).font(Theme.label).foregroundStyle(Theme.secondary)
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
    /// After the last page, there is only Dustpaw.
    private func goOn() { if welcome.index < welcome.pages.count - 1 { go(welcome.index + 1) } else { close() } }
    private func close() { withAnimation(.easeOut(duration: 0.3)) { welcome.end() } }
    private func swiped(_ by: Int) {
        withAnimation(.spring(duration: 0.35, bounce: 0)) { pull = 0 }
        go(welcome.index + by)
    }
    /// The files come out of the cat, then find their places.
    private func play(_ page: Welcome.Page) async {
        func after(_ seconds: Double, _ next: KindsArt.Spread) async {
            if !reduceMotion { try? await Task.sleep(for: .seconds(seconds)) }
            if !Task.isCancelled { spread = next }
        }
        switch page {
        case .hello:
            // The cat first.
            if spread == .inside { await after(0.9, .around); if !Task.isCancelled, !reduceMotion { CatWebView.current?.play("hop") } } else { spread = .around }
        case .files: spread = .places
        default: spread = .gone
        }
    }

    // MARK: what is on it

    private func cat(_ set: WelcomeSet, _ page: Welcome.Page) -> some View {
        let isAlone = page == .hello, isLast = page == .folders, height = isLast ? set.cat : (isAlone ? 290 : 176) * set.k
        let act: Mood.Act = page != .folders ? .clean : welcome.isAnswered ? .cheering : .asking
        return CatView(act: act).frame(width: height * 1.1, height: height)
            .contentShape(.rect).onTapGesture { CatWebView.current?.play("hop") }
            .background(alignment: .bottom) { GroundShadow(cat: height) }
            .background { DotHalo(scale: height / 154) }
            .position(x: isAlone || isLast ? set.size.width / 2 : set.art.minX - 105 * set.k, y: isLast ? set.top + height / 2 : set.art.maxY - height / 2 + (isAlone ? 0 : 8 * set.k))
            .accessibilityHidden(true)
    }

    @ViewBuilder private func art(_ page: Welcome.Page, _ set: WelcomeSet, isHere: Bool) -> some View {
        switch page {
        case .hello, .files: Color.clear
        case .dev: CopiesArt(isHere: isHere, k: set.k)
        case .updates: UpdatesArt(isHere: isHere, k: set.k)
        case .calendar: MonthArt(isHere: isHere, k: set.k)
        case .menuBar: MenuBarArt(isHere: isHere, k: set.k)
        case .folders: DoorsView(gates: welcome.gates, doors: welcome.doors)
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
        let number = [3: "three", 4: "four", 5: "five"][welcome.gates.count] ?? "\(welcome.gates.count)"
        switch page {
        case .hello: return ("Meet Dustpaw.", "See what fills your Mac, and choose what goes.")
        case .files: return ("What do you keep, and where?", "Files shows what fills each place of your Mac.\nBlue is what you have not opened for 6 months.")
        case .dev: return ("What did your tools leave behind?", "AI and dev finds the copies, the build files and the tools\nthat nobody uses any more.")
        case .updates: return ("Are your tools up to date?", "AI and dev checks them when you ask,\nand updates them in one go.")
        case .calendar: return ("When did it all come?", "Calendar puts each thing on the day it arrived.")
        case .menuBar: return ("Your Mac, at a glance.", "Dustpaw \(isKept ? "is" : "can stay") in the menu bar: storage, memory,\ntemperature, battery and a speed test.")
        case .folders:
            if welcome.isAnswered { return ("All set.", welcome.doors.contains(.closed) ? "Dustpaw leaves the others alone. You can change it in\nSystem Settings, Privacy & Security." : "Your files are being read. The rest is up to you.") }
            if welcome.isUpdate { return ("Dustpaw is up to date.", "For macOS, a new version is a new app:\nit asks its \(number) questions again.") }
            return ("May Dustpaw look in here?", "macOS asks \(number) questions, one for each.\nNothing is deleted without you.")
        }
    }

    /// In the menu bar already: the replay has nothing to offer.
    private var isKept: Bool { welcome.isReplay && keeper.isOn }

    /// The first one stays where it is from page to page. With a question, the two of them share the middle.
    private var buttons: some View {
        let isLast = welcome.page == .folders, isMenu = welcome.page == .menuBar && !isKept, isPair = isMenu || isLast && !welcome.isAnswered
        return Button(isLast ? welcome.isAnswered ? "Open Dustpaw" : welcome.isAsking ? "macOS is asking…" : "Look into them" : isMenu ? "Keep it there" : welcome.page == .menuBar ? "Done" : "Continue") { next() }
            .buttonStyle(ActionButtonStyle(kind: .primary)).frame(width: 168).keyboardShortcut(.defaultAction).disabled(welcome.isAsking)
            .overlay(alignment: .leading) {
                Button("Not now") { if isMenu { goOn() } else { withAnimation(.easeOut(duration: 0.3)) { welcome.notNow() } } }.buttonStyle(ActionButtonStyle()).frame(width: 96).keyboardShortcut(.cancelAction)
                    .offset(x: -104).opacity(isPair ? 1 : 0).disabled(!isPair || welcome.isAsking).accessibilityHidden(!isPair)
            }
            .offset(x: isPair ? 52 : 0)
            .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0), value: isPair)
    }
    private func next() {
        if welcome.page == .menuBar, !isKept {
            Task { await keeper.turn(on: true) }
            // The page says it, then "Done" closes it.
            if welcome.isReplay { return }
        }
        guard welcome.page == .folders else { return goOn() }
        guard !welcome.isAnswered else { return close() }
        Task {
            await welcome.ask()
            AccessibilityNotification.Announcement("\(said(.folders).title) \(said(.folders).line)").post()
            if !reduceMotion { CatWebView.current?.play("hop") }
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
    /// The middle of the buttons.
    let button: Double
    /// The last page, from top to bottom: the cat, then the middle of the words and of the list.
    let top: Double, cat: Double, said: Double, list: Double
    init(size: CGSize, doors: Int, isAlone: Bool) {
        let width = Double(size.width), height = Double(size.height)
        k = max(0.78, min(1.35, (height - 300) / 470, (width - 120) / 740))
        // Under the art: the words, the button and the dots.
        let top = max(56, (height - 300 * k - 226) / 2 + 6)
        (self.size, art) = (size, CGRect(x: width / 2 - 165 * k, y: top, width: 520 * k, height: 300 * k))
        let rows = DoorsView.height(doors), first = top + 300 * k + 40 + Self.words + 32
        // Up from the button, that does not move: in a small window, the cat takes what is left.
        let feet = first - 16 - 20 - rows - 14 - Self.words - 10
        cat = min(122 * k, feet - 24)
        // Without the other pages, the column has the middle of the window.
        let start = feet - cat, drop = isAlone ? (height - first - 16 - start) / 2 : 0
        button = first + drop; self.top = start + drop
        said = self.top + cat + 10 + Self.words / 2; list = said + Self.words / 2 + 14 + rows / 2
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

/// Six kinds of files: around the cat, then where they are on the Mac.
private struct KindsArt: View {
    enum Spread { case inside, around, places, gone }
    private struct Kind { let icon: Icon, place: String, unused: Double, spot: CGRect, angle: Double }
    private static let all: [Kind] = [
        Kind(icon: .video, place: "Movies", unused: 0.62, spot: CGRect(x: 10, y: 30, width: 160, height: 150), angle: 152),
        Kind(icon: .photo, place: "Pictures", unused: 0.36, spot: CGRect(x: 178, y: 109, width: 180, height: 71), angle: 28),
        Kind(icon: .document, place: "Documents", unused: 0.5, spot: CGRect(x: 348, y: 30, width: 162, height: 71), angle: 196),
        Kind(icon: .appWindow, place: "Applications", unused: 0.3, spot: CGRect(x: 178, y: 30, width: 162, height: 71), angle: -16),
        Kind(icon: .music, place: "Music", unused: 0.4, spot: CGRect(x: 366, y: 109, width: 144, height: 71), angle: 112),
        Kind(icon: .folder, place: "App data", unused: 0, spot: CGRect(x: 10, y: 226, width: 190, height: 64), angle: 68)
    ]
    @Binding var spread: Spread
    let isHere: Bool
    let set: WelcomeSet
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isPlaces = spread == .places
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                zone(CGRect(x: 0, y: 0, width: 520, height: 190), Theme.shown, "What the Finder shows", Theme.text)
                zone(CGRect(x: 0, y: 198, width: 520, height: 102), Theme.hidden, "What stays hidden", .white)
                door("AI and dev →", x: 210); door("Clean →", x: 364)
            }
            .opacity(isPlaces ? 1 : 0).animation(isPlaces ? .easeOut(duration: 0.3).delay(0.1) : .easeIn(duration: 0.15), value: isPlaces)
            ForEach(Self.all.indices, id: \.self) { n in tile(n) }
        }
        .allowsHitTesting(isHere).accessibilityHidden(true)
    }

    private func tile(_ n: Int) -> some View {
        let kind = Self.all[n], frame = frame(n), isPlace = spread == .places || spread == .gone, isDark = isPlace && n == 5
        let head = 38.0, isSeen = spread != .inside && spread != .gone
        let shape = RoundedRectangle(cornerRadius: isPlace ? 9 : 12)
        return ZStack(alignment: .topLeading) {
            isDark ? Theme.hiddenCard : Theme.raised
            Rectangle().fill(Theme.solid).frame(height: isPlace ? max(0, frame.height - head) * kind.unused : 0).frame(maxHeight: .infinity, alignment: .bottom)
            IconView(kind.icon).foregroundStyle(isDark ? .white : Theme.accent)
                .offset(x: isPlace ? 10 : (frame.width - 20) / 2, y: isPlace ? 10 : (frame.height - 20) / 2)
            Text(kind.place).font(.system(size: 12, weight: .semibold)).foregroundStyle(isDark ? .white : Theme.text).lineLimit(1).minimumScaleFactor(0.75)
            .frame(width: max(0, frame.width - 40), alignment: .leading).offset(x: 36, y: 12).opacity(isPlace ? 1 : 0)
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading).clipShape(shape)
        .background { shape.fill(Theme.raised).shadow(color: Theme.shadow.opacity(isPlace ? 0 : 0.14), radius: 5, y: 2) }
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

// MARK: menu bar

/// The corner of a screen, with the real panel in small.
private struct MenuBarArt: View {
    let isHere: Bool, k: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var speed = SpeedTest.Face(speed: .init(), phase: .download, note: "1 of 2")
    /// Nobody's Mac.
    private static let vitals = Vitals(free: 213e9, disk: 494e9, used: 9.8 * 1_073_741_824, memory: 16 * 1_073_741_824, busy: 12, heat: 47, power: .init(percent: 78, isPlugged: false, isCharging: false, minutes: 402))

    var body: some View {
        // Whole in every window: it is 552 points high, under the bar.
        let small = (300 * k - 39) / 552
        ZStack(alignment: .topTrailing) {
            Color(light: 0xDCE3EB, dark: 0x3A3E44)
            HStack(spacing: 12) {
                Image(nsImage: CatHead.image(width: 19)).padding(.horizontal, 7).frame(height: 22).background(Theme.text.opacity(0.1), in: .rect(cornerRadius: 5))
                IconView(.wifi)
                Text("14:32").font(Theme.label).monospacedDigit()
            }
            .padding(.trailing, 12).frame(maxWidth: .infinity, alignment: .trailing).frame(height: 28).background(Theme.background.opacity(0.72))
            BarView(figures: .init(vitals: Self.vitals, speed: speed), open: .constant(nil))
                .background { RoundedRectangle(cornerRadius: 18).fill(Theme.background).shadow(color: Theme.shadow.opacity(0.18), radius: 20, y: 12) }
                .scaleEffect(small, anchor: .topTrailing).frame(width: BarView.width * small, alignment: .topTrailing).padding(.trailing, 34).padding(.top, 33)
        }
        .frame(width: 520 * k, height: 300 * k, alignment: .topTrailing).clipShape(.rect(cornerRadius: 14))
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: isHere) {
            guard isHere else { return }
            // As a real one: fast at first, then it settles. Down, up, and what it is good for.
            var one = SpeedTest.Speed(latency: 14, server: "defra1-edge.aaplimg.com")
            for step in 0..<40 {
                if !reduceMotion { try? await Task.sleep(for: .milliseconds(step == 0 ? 500 : 90)) }
                if Task.isCancelled { return }
                let isUp = step >= 20, part = reduceMotion ? 1 : 1 - exp(-Double(step % 20) / 4)
                if isUp { one.up = 210 * part } else { one.down = 565 * part }
                speed = .init(speed: one, phase: isUp ? .upload : .download, note: isUp ? "2 of 2" : "1 of 2")
            }
            (one.down, one.up) = (565, 210)
            speed = .init(speed: one, note: "tested just now")
        }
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
                .background { RoundedRectangle(cornerRadius: 10).fill(Theme.raised).shadow(color: Theme.shadow.opacity(0.14), radius: 6, y: 2) }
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
        .background(isBlue ? Theme.solid : Theme.raised, in: shape).overlay { shape.strokeBorder(isBlue ? .clear : Theme.line) }
    }
}

// MARK: updates

/// Four tools are late. One click, and each gets its new version.
private struct UpdatesArt: View {
    let isHere: Bool, k: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 1: they come in. 2: what is new. 3: the click. From 4: one more is done.
    @State private var step = 0
    private static let tools: [(name: String, by: String, old: String, new: String)] = [("ripgrep", "Homebrew", "14.1", "14.2"), ("prettier", "npm", "3.4", "3.6"), ("ruff", "uv", "0.8", "0.9"), ("pdf-forms", "Claude Code", "1.2", "1.3")]

    var body: some View {
        let count = Self.tools.count, done = max(0, step - 3), isOver = done == count
        VStack(spacing: 9 * k) {
            HStack {
                Text(isOver ? "All up to date" : "\(count - done) \(count - done == 1 ? "has" : "have") a newer version").font(.system(size: 14, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                Spacer()
                Text(isOver ? "Done" : "Update \(count)").font(Theme.label).foregroundStyle(.white).frame(width: 92, height: 30)
                    .background(Theme.solid.opacity(step > 3 ? 0.45 : 1), in: .rect(cornerRadius: 8)).scaleEffect(step == 3 && !reduceMotion ? 0.93 : 1)
            }
            .frame(height: 34 * k).opacity(step > 1 ? 1 : 0)
            ForEach(Self.tools.indices, id: \.self) { n in
                row(Self.tools[n], isLate: step > 1, isDone: done > n).frame(height: 56 * k)
                    .offset(y: step > 0 || reduceMotion ? 0 : 14).opacity(step > 0 ? 1 : 0)
                    .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.2).delay(Double(n) * 0.06), value: step > 0)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.2), value: step)
        .task(id: isHere) {
            // Once out of sight, not on the way out.
            guard isHere else { try? await Task.sleep(for: .seconds(0.3)); if !Task.isCancelled { step = 0 }; return }
            for (next, pause) in [(1, 0.25), (2, 0.7), (3, 1.1), (4, 0.35), (5, 0.4), (6, 0.4), (7, 0.4)] {
                if !reduceMotion { try? await Task.sleep(for: .seconds(pause)) }
                if Task.isCancelled { return }
                step = max(step, next)
            }
        }
    }

    private func row(_ tool: (name: String, by: String, old: String, new: String), isLate: Bool, isDone: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return HStack(spacing: 12) {
            if tool.by == Tool.claude.rawValue { OwnerMark(owner: .tool(.claude), size: 22) } else { IconView(.terminalMenu).foregroundStyle(Theme.accent).frame(width: 22) }
            VStack(alignment: .leading, spacing: 0) { Text(tool.name).font(.system(size: 13, weight: .semibold)); Text(tool.by).font(.system(size: 11.5)).foregroundStyle(Theme.secondary) }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Text(tool.old).foregroundStyle(Theme.secondary).opacity(isDone ? 0 : 1)
                Text("→").foregroundStyle(Theme.secondary).opacity(isLate && !isDone ? 1 : 0)
                Text(tool.new).foregroundStyle(isDone ? Theme.text : Theme.accent).opacity(isLate ? 1 : 0)
                IconView(.circleCheckSolid).foregroundStyle(Mood.Level.good.fill).scaleEffect(isDone || reduceMotion ? 1 : 0.5).opacity(isDone ? 1 : 0)
            }
            .font(.system(size: 13, weight: .medium)).monospacedDigit()
        }
        .padding(.horizontal, 14).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.raised, in: shape).overlay { shape.strokeBorder(Theme.line) }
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
            .background { RoundedRectangle(cornerRadius: 10).fill(Theme.raised).shadow(color: Theme.shadow.opacity(0.18), radius: 9, y: 3) }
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
            Rectangle().fill(Theme.solid).frame(height: step > 1 ? (h - 22) * full : 0).frame(maxHeight: .infinity, alignment: .bottom)
                .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.1).delay(Double(day) * 0.012), value: step > 1)
            Text("\(day)").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.text).padding(.leading, 7).padding(.top, 4)
        }
        .frame(width: w, height: h).clipShape(shape)
        .overlay { shape.inset(by: -2.5).stroke(Theme.accent, lineWidth: 2).opacity(isChosen ? 1 : 0) }
    }
}

// MARK: the folders

/// What macOS asks about, why, and what it was told.
struct DoorsView: View {
    let gates: [Welcome.Gate], doors: [Welcome.Door]
    /// Five of them take the room of three.
    private static func row(_ count: Int) -> (height: Double, gap: Double) { count > 3 ? (46, 6) : (70, 10) }
    static func height(_ count: Int) -> Double { Double(count) * (row(count).height + row(count).gap) - row(count).gap }

    var body: some View {
        let isTight = gates.count > 3, side: CGFloat = isTight ? 30 : 40, row = Self.row(gates.count)
        VStack(spacing: row.gap) {
            ForEach(gates.indices, id: \.self) { n in
                let gate = gates[n], door = doors[n], isAsking = door == .asking, shape = RoundedRectangle(cornerRadius: 12)
                HStack(spacing: 14) {
                    FolderPicture(room: gate.room).frame(width: side, height: side)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(gate.name).font(isTight ? .system(size: 13.5, weight: .semibold) : Theme.title)
                        Text(gate.why).font(isTight ? Theme.caption : Theme.body).foregroundStyle(Theme.secondary)
                    }
                    // The answer comes later: nothing moves for it.
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    answer(door).fixedSize()
                }
                .padding(.horizontal, 16).frame(width: 480, height: row.height)
                .background(isAsking ? Theme.selection : Theme.raised, in: shape).overlay { shape.strokeBorder(isAsking ? Theme.accent : Theme.line) }
                .accessibilityElement(children: .combine)
            }
        }
        .animation(.easeOut(duration: 0.2), value: doors)
    }

    @ViewBuilder private func answer(_ door: Welcome.Door) -> some View {
        switch door {
        case .next: EmptyView()
        case .asking: HStack(spacing: 7) { ProgressView().controlSize(.small); Text("Asking…").font(Theme.label).foregroundStyle(Theme.accent) }.transition(.opacity)
        case .open:
            HStack(spacing: 6) { IconView(.circleCheckSolid).foregroundStyle(Mood.Level.good.fill); Text("Allowed").font(Theme.label) }.transition(.opacity.combined(with: .scale(scale: 0.95)))
        case .closed: Text("Not allowed").font(Theme.label).foregroundStyle(Theme.secondary).transition(.opacity)
        }
    }
}
