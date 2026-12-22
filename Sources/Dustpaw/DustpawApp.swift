import SwiftUI

@main
struct DustpawApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = Model()

    var body: some Scene {
        Window("Dustpaw", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 940, minHeight: 680)
                .preferredColorScheme(.light)
                .onAppear { delegate.model = model; model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 770)
        .commands {
            CommandMenu("Mole") {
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
                    VStack(spacing: 0) {
                        HeroView(height: min(200, max(142, geo.size.height * 0.21)))
                        Theme.line.frame(height: 1)
                        ZStack {
                            if let run = model.run {
                                RunView(run: run).transition(.opacity)
                            } else if let report = model.report {
                                ReportView(report: report, isPending: report.id == model.pending(report.action)?.id).id(report.id).transition(.opacity)
                            } else {
                                MetricsView().transition(.opacity)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.run == nil).animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.report?.id)
                    }
                    Theme.line.frame(width: 1)
                    RailView().frame(width: 264)
                } }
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
