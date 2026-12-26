import Foundation
import Observation
import SwiftUI

/// Moves what was chosen to the Trash, and brings the last one back.
@MainActor @Observable
final class Trash {
    /// Read for a few seconds. Without a way back, it says why nothing moved, unless it `isDone`.
    struct Note: Identifiable { let id = UUID(); let text: String; var undo: (() -> Void)?; var isDone = false }
    struct Question { let name: String; let risks: [String]; let go: () -> Void }

    private(set) var note: Note?
    /// What can be lost, to read before saying yes.
    var question: Question?

    private let files: FilesModel
    let ai: AIModel
    /// Returns where the item is now.
    private let put: (URL) throws -> URL

    init(files: FilesModel, ai: AIModel, put: @escaping (URL) throws -> URL = Trash.put) {
        self.files = files
        self.ai = ai
        self.put = put
    }

    /// Everything or nothing: half a conversation is of no use. False when nothing moved, or not yet.
    @discardableResult func move(_ name: String, _ items: [URL], risks: [String] = [], says: String? = nil) -> Bool {
        guard items.allSatisfy(\.isThere) else { forgetMissing(items); return false }
        guard risks.isEmpty else {
            question = Question(name: name, risks: risks) { [weak self] in self?.move(name, items) }
            return false
        }
        let lists = [files.keep(), ai.keep()]
        var moved: [(from: URL, to: URL)] = []
        do {
            for item in items { moved.append((item, try put(item))) }
            say(says ?? "“\(name)” is in the Trash.") { [weak self, moved] in self?.bringBack(name, moved, lists) }
        } catch {
            for one in moved.reversed() { try? FileManager.default.moveItem(at: one.to, to: one.from) }
            say(error.localizedDescription)
            moved = []
        }
        forgetMissing(items)
        return !moved.isEmpty
    }

    /// Why something stays where it is.
    func refuse(_ reason: String) { say(reason) }
    /// What left without the Trash.
    func tell(_ text: String) { say(text, isDone: true) }

    private func bringBack(_ name: String, _ moved: [(from: URL, to: URL)], _ lists: [() -> Void]) {
        do {
            for one in moved { try FileManager.default.moveItem(at: one.to, to: one.from) }
            note = nil
            AccessibilityNotification.Announcement("“\(name)” is back.").post()
        } catch { say(error.localizedDescription) }
        // Without what is still in the Trash.
        for putBack in lists { putBack() }
        forgetMissing(moved.map(\.from))
    }

    private func forgetMissing(_ items: [URL]) { files.forget(items.filter { !$0.isThere }.map(\.path)); ai.forgetMissing() }

    private func say(_ text: String, isDone: Bool = false, undo: (() -> Void)? = nil) {
        let note = Note(text: text, undo: undo, isDone: isDone)
        self.note = note
        AccessibilityNotification.Announcement(text).post()
        Task {
            try? await Task.sleep(for: .seconds(10))
            if self.note?.id == note.id { self.note = nil }
        }
    }

    nonisolated static func put(_ item: URL) throws -> URL {
        var there: NSURL?
        try FileManager.default.trashItem(at: item, resultingItemURL: &there)
        return there as URL? ?? item
    }
}

/// Over the list: what just left and the way back, or why it stays. It also asks the question.
struct TrashNote: View {
    @Environment(Trash.self) private var trash
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let note = trash.note {
                HStack(spacing: 10) {
                    if note.isDone { IconView(.circleCheckSolid).foregroundStyle(Mood.Level.good.fill) } else if note.undo == nil { IconView(.warningSolid).foregroundStyle(Mood.Level.warning.fill) } else { IconView(.trash).foregroundStyle(Theme.secondary) }
                    Text(note.text).font(Theme.body).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    if let undo = note.undo {
                        Button(action: undo) { Text("Undo").font(Theme.label).foregroundStyle(Theme.accent).padding(8).contentShape(.rect) }
                            .buttonStyle(.plain).keyboardShortcut("z").padding(.trailing, -8)
                    }
                }
                .padding(.horizontal, 14).frame(minHeight: 42).padding(.vertical, 2)
                .background { RoundedRectangle(cornerRadius: 10).fill(.white).shadow(color: Theme.text.opacity(0.15), radius: 12, y: 6) }
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0xCDD4DB)) }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
                .id(note.id)
            }
        }
        .animation(.easeOut(duration: 0.18), value: trash.note?.id)
        .confirmationDialog("Move “\(trash.question?.name ?? "")” to the Trash?", isPresented: Binding { trash.question != nil } set: { if !$0 { trash.question = nil } }, presenting: trash.question) { question in
            Button("Move to Trash", role: .destructive, action: question.go)
            Button("Cancel", role: .cancel) {}
        } message: { Text($0.risks.joined(separator: "\n")) }
    }
}

/// The quick way, on the line under the pointer. VoiceOver has an action on the line itself.
struct TrashIcon: View {
    var title = "Move to Trash"
    let action: () -> Void
    @State private var isHovered = false
    var body: some View {
        Button(action: action) {
            IconView(.trash).frame(width: 28, height: 28)
                .foregroundStyle(isHovered ? Mood.Level.critical.ink : Theme.secondary)
                .background(isHovered ? Theme.danger : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
        }
        .buttonStyle(.plain).focusable(false)
        .onHover { isHovered = $0 }
        .help(title).accessibilityHidden(true)
    }
}
