import SwiftUI

@main
struct DustpawApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = Model()
    @State private var files = FilesModel()
    @State private var ai = AIModel()

    var body: some Scene {
        Window("Dustpaw", id: "main") {
            RootView()
                .environment(model)
                .environment(files)
                .environment(ai)
                .frame(minWidth: 940, minHeight: 680)
                .preferredColorScheme(.light)
                .onAppear { delegate.model = model; model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 770)
        .commands {
            CommandMenu("Mole") {
                Button("Run a checkup") { model.checkup() }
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
                GeometryReader { geo in HStack(spacing: 0) {
                    SidebarView().frame(width: 208)
                    VStack(spacing: 0) {
                        let isList = model.page.isList, height = min(190, max(142, geo.size.height * 0.21))
                        // Out of sight on the lists, not gone: the cat would load again on the way back.
                        HeroView(height: height, isNarrow: geo.size.width < 1010)
                            .frame(height: isList ? 0 : height, alignment: .top).opacity(isList ? 0 : 1).accessibilityHidden(isList)
                        ZStack { content }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.page)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.current == nil)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.report?.id)
                    }
                    .clipShape(.rect(cornerRadius: 10))
                    .background { RoundedRectangle(cornerRadius: 10).fill(.white).shadow(color: Theme.text.opacity(0.08), radius: 1.5, y: 1) }
                    .padding([.top, .trailing, .bottom], 8)
                } }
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
            if case .active(let point) = phase { CatWebView.current?.look(at: point) } else { CatWebView.current?.look(at: nil) }
        }
        .onChange(of: model.mood.title) { _, title in
            AccessibilityNotification.Announcement("\(title) \(model.mood.detail)").post()
        }
    }

    @ViewBuilder private var content: some View {
        switch model.page {
        case .overview: MetricsView().transition(.opacity)
        case .apps, .large, .old, .duplicates: FilesView(page: model.page).transition(.opacity)
        case .conversations: ConversationsView().transition(.opacity)
        case .repos: ReposView().transition(.opacity)
        case .history: HistoryView().transition(.opacity)
        case .clean, .optimize:
            if let run = model.current {
                RunView(run: run).transition(.opacity)
            } else if let report = model.report {
                ReportView(report: report, isPending: report.id == model.pending(report.action)?.id).id(report.id).transition(.opacity)
            } else {
                Text(model.page == .clean
                     ? "A scan takes 1 to 4 minutes and changes nothing. You get a report sorted by risk, then you decide what goes."
                     : "A check changes nothing. You get the list of possible fixes, then you decide.")
                    .font(Theme.body).foregroundStyle(Theme.secondary)
                    .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).transition(.opacity)
            }
        }
    }
}

struct MissingMoleView: View {
    var body: some View {
        VStack(spacing: 16) {
            CatView(act: .asleep).frame(width: 248, height: 208).accessibilityHidden(true)
            Text("Mole is missing.").font(Theme.display).tracking(-0.6)
            Text("Dustpaw needs the free Mole command line tool. Install it with “brew install mole”, then open Dustpaw again.")
                .font(Theme.body).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
