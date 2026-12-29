import AppKit
import SwiftUI

/// The apps open on this Mac, each known by its identifier or by where it is. Tests have their own.
struct OpenApps: Sendable {
    var isOpen: @Sendable (String) -> Bool = { !OpenApps.find($0).isEmpty }
    /// The normal way: the app can still ask to save, or stay.
    var quit: @Sendable (String) -> Void = { for app in OpenApps.find($0) { app.terminate() } }
    /// Each time one opens or is really gone. macOS posts no notification for an app of the menu bar, but its list changes at once.
    var changes: @Sendable () -> AsyncStream<Void> = {
        AsyncStream { post in
            let watch = NSWorkspace.shared.observe(\.runningApplications) { _, _ in post.yield() }
            post.onTermination = { _ in watch.invalidate() }
        }
    }
    /// How long an app may take before Dustpaw says that it stays open. Docker stops its virtual machine first.
    var patience = Duration.seconds(30)

    private static func find(_ app: String) -> [NSRunningApplication] {
        guard app.hasPrefix("/") else { return NSRunningApplication.runningApplications(withBundleIdentifier: app) }
        return NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.resolvingSymlinksInPath().path == app }
    }
}

/// Apps that have to close before Dustpaw goes on.
@MainActor @Observable
final class Closing: Identifiable {
    struct App: Hashable, Sendable { let name: String, key: String }

    /// Those still open.
    private(set) var open: [App]
    private var asked: Set<App> = []
    private var isLate = false
    private let needed: [App], apps: OpenApps
    private var clock: Task<Void, Never>?

    /// Nil when they are all closed already.
    init?(_ needed: [App], _ apps: OpenApps) {
        self.needed = needed
        self.apps = apps
        open = needed.filter { apps.isOpen($0.key) }
        if open.isEmpty { return nil }
    }

    /// Comes back the moment they are all closed, or once its task is cancelled.
    func wait() async {
        // Listens, then looks: one that closes in between is not missed.
        var news = apps.changes().makeAsyncIterator()
        repeat {
            let left = needed.filter { apps.isOpen($0.key) }
            // The last ones keep their names: the message is still there for a moment.
            if left.isEmpty { return }
            open = left
        } while await news.next() != nil
    }

    func quit() {
        asked.formUnion(open); isLate = false
        for app in open { apps.quit(app.key) }
        clock?.cancel()
        clock = Task { [weak self, patience = apps.patience] in
            try? await Task.sleep(for: patience)
            if !Task.isCancelled { self?.isLate = true }
        }
    }

    // MARK: words

    private var isAsked: Bool { asked.isSuperset(of: open) }
    var isWaiting: Bool { isAsked && !isLate }
    private var isOne: Bool { open.count == 1 }
    private var names: String { open.map(\.name).joined(separator: " and ") }
    var title: String { isWaiting ? "Waiting for \(names)\(isOne ? " to close" : "")…" : "\(names) \(isOne ? "is" : "are")\(isAsked ? " still" : "") open" }
    var text: String {
        let they = isOne ? "It" : "They"
        return !isAsked ? "\(they) must close first. Dustpaw goes on by itself right after." : isLate ? "\(they) may be asking you something. Dustpaw keeps waiting." : "This can take a moment. \(they) may ask you to save your work."
    }
    var quitTitle: String { isOne ? "Quit \(names)" : "Quit both" }
}

/// What it waits for, and a button to quit it. It keeps its size from the first word to the last.
struct ClosingView: View {
    let closing: Closing
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 7) {
                if closing.isWaiting { ProgressView().controlSize(.small).accessibilityHidden(true) }
                Text(closing.title).font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
            }
            .frame(height: 20)
            Text(closing.text).font(.system(size: 12.5)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
            HStack(spacing: 8) {
                Button("Cancel") { dismiss() }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction).frame(width: 84)
                Button(closing.quitTitle) { closing.quit() }.buttonStyle(ActionButtonStyle(kind: .primary)).disabled(closing.isWaiting)
            }
            .padding(.top, 2)
        }
        .padding(18).frame(width: 308)
        .foregroundStyle(Theme.text).background(Theme.background)
        .onChange(of: closing.title) { AccessibilityNotification.Announcement(closing.title).post() }
    }
}
