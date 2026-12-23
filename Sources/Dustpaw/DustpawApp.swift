import SwiftUI

@main
struct DustpawApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = Model()
    @State private var files: FilesModel
    @State private var ai: AIModel
    @State private var trash: Trash

    init() {
        let files = FilesModel(), ai = AIModel()
        _files = State(initialValue: files)
        _ai = State(initialValue: ai)
        _trash = State(initialValue: Trash(files: files, ai: ai))
    }

    var body: some Scene {
        Window("Dustpaw", id: "main") {
            RootView()
                .environment(model)
                .environment(files)
                .environment(ai)
                .environment(trash)
                .frame(minWidth: 940, minHeight: 680)
                .preferredColorScheme(.light)
                .onAppear { delegate.model = model; model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 770)
        .commands {
            CommandGroup(before: .toolbar) {
                Button(model.isEditing ? "Done" : "Edit widgets") { model.toggleEditing() }.keyboardShortcut("e").disabled(model.snapshot == nil)
            }
            CommandMenu("Mole") {
                Button("Run a full checkup: Clean, then Optimize") { model.checkup() }
                    .keyboardShortcut("r").disabled(model.isRunning || !model.hasMole)
                Button("Scan caches") { model.preview(.clean) }
                    .keyboardShortcut("1").disabled(model.isRunning || !model.hasMole)
                Button("Check system") { model.preview(.optimize) }
                    .keyboardShortcut("2").disabled(model.isRunning || !model.hasMole)
                Divider()
                Button(model.isPaused ? "Resume monitoring" : "Pause monitoring") { model.togglePause() }
                    .keyboardShortcut("p").disabled(!model.hasMole)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: Model?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { model?.cancel(); Shield().lower() }
}

struct RootView: View {
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if model.hasMole {
                GeometryReader { geo in
                    let isList = model.page.isList, height = min(190, max(142, geo.size.height * 0.21))
                    let panel = CGSize(width: geo.size.width - 216, height: geo.size.height - 16), stage = model.isOnStage ? Stage(size: panel) : nil
                    HStack(spacing: 0) {
                        ZStack { if !model.isEditing { SidebarView().transition(aside) } }
                            .frame(width: 208)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.isEditing)
                        VStack(spacing: 0) {
                            // Out of sight on the lists, not gone: the cat would load again on the way back.
                            HeroView(height: height, isNarrow: geo.size.width < 1010, stage: stage)
                                .frame(height: isList ? 0 : stage?.size.height ?? height, alignment: .top).opacity(isList ? 0 : 1).accessibilityHidden(isList)
                            ZStack { content }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.page)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.current == nil)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.report?.id)
                                // Next to the details, never over their buttons.
                                .overlay(alignment: .bottomLeading) { if isList { TrashNote().padding(.leading, 20).padding(.bottom, 18).padding(.trailing, 272) } }
                        }
                        .animation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.1), value: stage == nil)
                        .modifier(StageSet(stage: Stage(size: panel)))
                        // Over the cat too: the dimmed page has no edge.
                        .overlayPreferenceValue(CardFrames.self) { frames in
                            GeometryReader { geo in
                                if let report = model.report, let id = model.card, let frame = frames[id], let block = report.blocks.first(where: { block in block.rows.contains { CardView.id(block.kind, $0) == id } }),
                                   let row = block.rows.first(where: { CardView.id(block.kind, $0) == id }) {
                                    OpenCard(row: row, kind: block.kind, canPick: report.canPick(row, block.kind) && report.id == model.pending(report.action)?.id, scale: report.heaviest, origin: geo[frame], room: geo.size).id(id)
                                }
                            }
                        }
                        .modifier(PageTurn(page: model.page))
                        .clipShape(.rect(cornerRadius: 10))
                        .background { RoundedRectangle(cornerRadius: 10).fill(.white).shadow(color: Theme.text.opacity(0.08), radius: 1.5, y: 1) }
                        .padding([.top, .trailing, .bottom], 8)
                    }
                    // Over the menu and the page: a widget goes from one to the other.
                    .overlay {
                        ZStack { if model.page == .overview, model.snapshot != nil { BoardView(window: geo.size, heroHeight: height).transition(.opacity) } }
                            .modifier(PageTurn(page: model.page))
                    }
                }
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
        .onChange(of: model.mood.title) { _, title in
            AccessibilityNotification.Announcement("\(title) \(model.mood.detail)").post()
        }
    }

    private var aside: AnyTransition { .opacity.combined(with: .offset(x: -16)) }

    @ViewBuilder private var content: some View {
        switch model.page {
        case .overview: MetricsView().transition(.opacity)
        case .apps, .large, .old, .duplicates: FilesView(page: model.page).transition(.opacity)
        case .toolbox: ToolboxView().transition(.opacity)
        case .programs: ProgramsView().transition(.opacity)
        case .conversations: ConversationsView().transition(.opacity)
        case .repos: ReposView().transition(.opacity)
        case .history: HistoryView().transition(.opacity)
        case .clean, .optimize:
            if !model.isOnStage, let report = model.report {
                ReportView(report: report, isPending: report.id == model.pending(report.action)?.id).id(report.id).transition(.opacity)
            }
        }
    }
}

/// From one page to another, everything fades out, changes place unseen, and fades in. The lists share one place: they only cross-fade.
struct PageTurn: ViewModifier {
    let page: Page
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let out = 0.15

    func body(content: Content) -> some View {
        let place = page.isList ? nil : page
        content
            .transaction(value: place) {
                $0.animation = reduceMotion ? nil : .linear(duration: 0.01).delay(Self.out)
                // Or the views inside would move while they are still seen.
                $0.disablesAnimations = true
            }
            .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? nil : place) { $0.opacity($1) } keyframes: { _ in
                LinearKeyframe(0, duration: Self.out, timingCurve: .easeIn)
                LinearKeyframe(1, duration: 0.25, timingCurve: .easeOut)
            }
    }
}

struct MissingMoleView: View {
    var body: some View {
        VStack(spacing: 16) {
            CatView(act: .asleep, size: CGSize(width: 248, height: 208)).frame(width: 248, height: 208).accessibilityHidden(true)
            Text("Mole is missing.").font(Theme.display).tracking(-0.6)
            Text("Dustpaw needs Mole, a free command line tool. Run “brew install mole”, then open Dustpaw again.")
                .font(Theme.body).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
