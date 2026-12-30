import SwiftUI

/// One program, two apps: the window, and the menu bar.
@main
enum Start {
    @MainActor static func main() { if Bundle.main.bundleIdentifier == Keeper.name { MenuBarApp.run() } else { DustpawApp.main() } }
}

struct DustpawApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model: Model
    @State private var files: FilesModel
    @State private var ai: AIModel
    @State private var days = DaysModel()
    @State private var rooms = MapModel(file: .applicationSupportDirectory.appending(path: "Dustpaw/map.json"))
    @State private var trash: Trash
    @State private var installers: Installers
    @State private var updates: UpdatesModel
    @State private var welcome: Welcome
    @State private var speed: SpeedTest
    @State private var own: OwnUpdate
    @State private var keeper = Keeper()
    @AppStorage(Look.key) private var look = Look.system

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let files = FilesModel(home: home, places: Place.all(home: home), apps: [URL(fileURLWithPath: "/Applications"), home.appending(path: "Applications")], file: .applicationSupportDirectory.appending(path: "Dustpaw/reading.json")), ai = AIModel()
        let model = Model(leftovers: { await ai.leftovers(in: files.pieces(), isWhole: files.isAllowed) }), speed = SpeedTest()
        _model = State(initialValue: model)
        _speed = State(initialValue: speed)
        _files = State(initialValue: files)
        _welcome = State(initialValue: Welcome(files: files))
        _ai = State(initialValue: ai)
        let trash = Trash(files: files, ai: ai)
        _trash = State(initialValue: trash)
        let installers = Installers(ai: ai, trash: trash), updates = UpdatesModel(ai: ai, files: files, trash: trash, file: .applicationSupportDirectory.appending(path: "Dustpaw/updates.json"))
        _installers = State(initialValue: installers)
        _updates = State(initialValue: updates)
        _own = State(initialValue: OwnUpdate(isBusy: { model.isRunning || installers.isRunning || updates.isChecking || speed.isRunning }))
    }

    var body: some Scene {
        Window("Dustpaw", id: "main") {
            RootView()
                .environment(model)
                .environment(files)
                .environment(ai)
                .environment(days)
                .environment(rooms)
                .environment(trash)
                .environment(installers)
                .environment(updates)
                .environment(welcome)
                .environment(speed)
                .environment(keeper)
                .environment(own)
                .frame(minWidth: 940, minHeight: 680)
                .onAppear { (delegate.model, delegate.installers, delegate.own) = (model, installers, own); model.start(); speed.watch() }
                // A test can have run in the menu bar.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    speed.reload()
                    if !welcome.isOn { Task { await own.lookOnceADay() } }
                }
                .task { await keeper.refresh() }
                // Not during the welcome.
                .task(id: welcome.isOn) { if !welcome.isOn { await own.lookOnceADay() } }
                .onChange(of: look) { NSApp.appearance = look.appearance }
                .alert(keeper.failure ?? "", isPresented: Binding { keeper.failure != nil } set: { if !$0 { keeper.failure = nil } }) {}
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 770)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Group {
                    Button("Settings…") { model.isMenuOpen.toggle() }.keyboardShortcut(",")
                    Button("Show Welcome") {
                        // It would play behind a question that waits for its answer.
                        guard !NSApp.windows.contains(where: { $0.attachedSheet != nil }) else { return }
                        model.isMenuOpen = false
                        withAnimation(.easeOut(duration: 0.3)) { welcome.replay() }
                    }
                    // It would hide what is running.
                    .disabled(!own.isFree)
                }
                .disabled(!model.hasMole || welcome.isOn || model.isEditing || own.isInstalling)
            }
            CommandGroup(before: .toolbar) {
                Button(model.isEditing ? "Done" : "Edit widgets") { model.toggleEditing() }.keyboardShortcut("e").disabled(!model.hasFigures || welcome.isOn || own.isInstalling)
            }
            CommandMenu("Mole") {
                // Mole reads the folders too.
                Group {
                    Button("Run a full checkup: Clean, then Optimize") { model.checkup() }
                        .keyboardShortcut("r").disabled(model.isRunning || !model.hasMole)
                    Button("Scan caches") { model.preview(.clean) }
                        .keyboardShortcut("1").disabled(model.isRunning || !model.hasMole)
                    Button("Check system") { model.preview(.optimize) }
                        .keyboardShortcut("2").disabled(model.isRunning || !model.hasMole)
                }
                .disabled(welcome.isOn || own.isInstalling)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: Model?
    var installers: Installers?
    var own: OwnUpdate?
    private var change: LookChange?
    /// Before the window: it opens in the chosen look.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.appearance = Look.saved(in: .standard).appearance
        change = LookChange()
    }
    /// An installer stopped halfway would leave half a tool.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let installers, let own, installers.isRunning || own.state == .installing else { return .terminateNow }
        installers.stop(); own.leave()
        Task { while installers.isRunning || own.state == .installing { try? await Task.sleep(for: .milliseconds(100)) }; sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidChangeOcclusionState(_ notification: Notification) { model?.isOutOfSight = !NSApp.occlusionState.contains(.visible) }
    func applicationWillTerminate(_ notification: Notification) { model?.cancel(); Shield().lower() }
}

struct RootView: View {
    @Environment(Model.self) private var model
    @Environment(Installers.self) private var installers
    @Environment(UpdatesModel.self) private var updates
    @Environment(Welcome.self) private var welcome
    @Environment(OwnUpdate.self) private var own
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var veil = Veil()
    /// Waiting for the page to be out of sight.
    @State private var changes: [() -> Void] = []

    var body: some View {
        Group {
            if model.hasMole, welcome.isOn, !welcome.isReplay {
                WelcomeView()
            } else if model.hasMole {
                GeometryReader { geo in
                    let isList = model.page.isList, height = min(190, max(142, geo.size.height * 0.21)), hero = model.page.hasBlocks ? 132 : height
                    let panel = CGSize(width: geo.size.width - 216, height: geo.size.height - 16), whole = Stage(size: panel, hasSliders: model.page == .optimize), stage = model.isOnStage ? whole : nil
                    HStack(spacing: 0) {
                        // The menu stays in sight while the page changes: its rings keep their moves.
                        ZStack { if !model.isEditing { SidebarView().transaction { $0.disablesAnimations = false }.transition(aside) } }
                            .frame(width: 208)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.isEditing)
                        VStack(spacing: 0) {
                            // Out of sight on the lists, not gone: the cat would load again on the way back.
                            HeroView(height: hero, isNarrow: geo.size.width < 1010, stage: stage)
                                .frame(height: isList ? 0 : stage?.size.height ?? hero, alignment: .top).opacity(isList ? 0 : 1).accessibilityHidden(isList)
                            ZStack { content }
                                .environment(\.sought, model.sought).environment(\.updatesAsked, model.updatesAsked)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.page)
                                // Next to the details, never over their buttons.
                                .overlay(alignment: .bottomLeading) { if isList || model.page.hasBlocks { TrashNote().padding(.leading, 20).padding(.bottom, 18).padding(.trailing, 272) } }
                        }
                        .modifier(StageSet(stage: whole))
                        .environment(\.isNarrow, geo.size.width < 1010)
                        // Over the cat too: the dimmed page has no edge.
                        .overlayPreferenceValue(CardFrames.self) { frames in
                            GeometryReader { geo in
                                if let report = model.report, let id = model.card, let frame = frames[id], let block = report.blocks.first(where: { block in block.rows.contains { CardView.id(block.kind, $0) == id } }),
                                   let row = block.rows.first(where: { CardView.id(block.kind, $0) == id }) {
                                    OpenCard(row: row, kind: block.kind, canPick: report.canPick(row, block.kind) && report.id == model.pending(report.action)?.id, scale: report.heaviest, origin: geo[frame], room: geo.size).id(id)
                                }
                            }
                        }
                        .modifier(veil)
                        .clipShape(.rect(cornerRadius: 10))
                        .background { RoundedRectangle(cornerRadius: 10).fill(Theme.background).shadow(color: Theme.shadow.opacity(0.08), radius: 1.5, y: 1) }
                        .padding([.top, .trailing, .bottom], 8)
                        // Its shortcuts too: ⌘⌫ would delete a line nobody sees.
                        .disabled(model.isArranging).accessibilityHidden(model.isArranging)
                    }
                    // Over the menu and the page: a widget goes from one to the other.
                    .overlay {
                        ZStack { if model.page == .overview, model.hasFigures { BoardView(window: geo.size, heroHeight: height).transition(.opacity) } }
                            .modifier(veil)
                    }
                    .overlay { Arranging().padding(.leading, 208).padding([.top, .trailing, .bottom], 8) }
                    // Its shortcuts too: a new version is taking its place.
                    .disabled(own.isInstalling)
                    .overlay { SettingsMenu() }
                }
                // Under the replay, the page stays as it was left. Its shortcuts and its swipes wait.
                .disabled(welcome.isOn).accessibilityHidden(welcome.isOn)
                .overlay { if welcome.isOn { WelcomeView().transition(.opacity) } }
                .background(Theme.backdrop)
            } else {
                MissingMoleView()
            }
        }
        .foregroundStyle(Theme.text)
        .background(Theme.background)
        .ignoresSafeArea()
        // The cat's eyes follow the pointer anywhere in the window.
        .onContinuousHover(coordinateSpace: .global) { phase in
            if case .active(let point) = phase { CatWebView.current?.pointer = point } else { CatWebView.current?.pointer = nil }
        }
        .sheet(item: Binding { installers.plan } set: { installers.plan = $0 }) { PlanView(plan: $0) }
        .sheet(isPresented: Binding { updates.isAsking } set: { updates.isAsking = $0 }) { AskUpdatesView() }
        .onChange(of: reduceMotion, initial: true) { model.turn = reduceMotion ? { $0() } : turn }
        .onChange(of: veil.isComing) { if veil.isComing { withAnimation(.easeOut(duration: 0.25)) { veil.isComing = false } } }
    }

    /// From one page to another: the old one fades out, then the new one fades in.
    private func turn(_ change: @escaping () -> Void) {
        changes.append(change)
        guard changes.count == 1 else { return }
        withAnimation(.easeIn(duration: 0.15)) { veil.isLeaving = true } completion: {
            var cut = Transaction(); cut.disablesAnimations = true
            withTransaction(cut) {
                // One change may start another.
                while !changes.isEmpty { changes[0](); changes.removeFirst() }
                veil = Veil(isComing: true)
            }
        }
    }

    private var aside: AnyTransition { .opacity.combined(with: .offset(x: -16)) }

    @ViewBuilder private var content: some View {
        switch model.page {
        case .overview: MetricsView().transition(.opacity)
        case .calendar: CalendarView().transition(.opacity)
        case .files: FilesView().transition(.opacity)
        case .dev: DevView().transition(.opacity)
        case .history: HistoryView().transition(.opacity)
        case .clean, .optimize:
            if !model.isOnStage, let report = model.report {
                ReportView(report: report, isPending: report.id == model.pending(report.action)?.id).id(report.id).transition(.opacity)
            }
        }
    }
}

/// The widgets of the menu bar, in place of the page.
struct Arranging: View {
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        @Bindable var model = model
        ZStack { if model.isArranging { BarEditor(isOpen: $model.isArranging).transition(.opacity) } }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.isArranging)
    }
}

/// Two steps, so that the page is out of sight in the very frame where it changes. On a busy Mac, a fade can end without having been drawn.
struct Veil: ViewModifier {
    var isLeaving = false, isComing = false
    func body(content: Content) -> some View { content.opacity(isLeaving ? 0 : 1).opacity(isComing ? 0 : 1) }
}

struct MissingMoleView: View {
    var body: some View {
        VStack(spacing: 16) {
            CatView(act: .asleep).frame(width: 248, height: 225).accessibilityHidden(true)
            Text("Mole is missing.").font(Theme.display).tracking(-0.6)
            Text("Dustpaw needs Mole, a free command line tool. Run “brew install mole” or, without Homebrew, the line that installed Dustpaw. Then open Dustpaw again.")
                .font(Theme.body).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
