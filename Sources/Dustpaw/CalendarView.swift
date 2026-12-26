import SwiftUI

/// Worked out from what the two other pages read, and kept until the app quits.
@MainActor @Observable
final class DaysModel {
    /// Nil until it is worked out once.
    private(set) var years: [Block]?
    /// The last one, until someone picks another.
    var year: String?
    /// What to show of them.
    var pick = Days.Pick.all
    /// What the years hold now: they come a little after the choice.
    private(set) var drawn = Days.Pick.all
    var root: Block? { years?.first { $0.id == year } ?? years?.last }
    @ObservationIgnored private var drawing: Task<Void, Never>?

    /// Away from the main thread. A page that would look the same is left alone.
    func draw(_ files: FilesModel, _ ai: AIModel) {
        drawing?.cancel()
        drawing = Task {
            guard !Task.isCancelled, let scan = files.scan else { return }
            let home = files.home, apps = files.apps ?? [], things = ai.things, isWhole = ai.date != nil, pick = pick
            // Until the projects are known, what they hold waits with them.
            let counted = ai.places.union(ai.leftovers == nil ? scan.pieces.filter { $0.kind == .project }.map(\.path) : [])
            let new = await Task.detached(priority: .userInitiated) { pick == .all ? Days.years(scan.items, apps, things, counted: counted, isWhole: isWhole, home: home) : Days.years(scan.items, pick) }.value
            guard !Task.isCancelled else { return }
            if new != years { years = new }
            if drawn != pick { drawn = pick }
        }
    }
}

/// When things arrived: a year, a month, a day, then the blocks of the other pages.
struct CalendarView: View {
    @Environment(DaysModel.self) private var days
    @Environment(FilesModel.self) private var files
    @Environment(AIModel.self) private var ai

    var body: some View {
        VStack(spacing: 10) {
            RefusedLine()
            ZStack {
                if let root = days.root {
                    BlocksView(root: root, words: Days.words) { block, state in
                        if DevBlocks.opens(block) == nil { FilesList(block: block, state: state) } else { DevList(root: root, block: block, state: state) }
                    }
                    .id("\(days.drawn) \(root.id)").transition(.opacity)
                } else if days.years == nil {
                    Color.clear
                } else {
                    Message(title: "Nothing to show", text: days.drawn == .large ? "No file takes 100 MB." : days.drawn == .old ? "You have opened everything within 6 months." : "Files under 1 MB are not listed.") { IconView(.calendar) }
                }
            }
            .animation(.easeOut(duration: 0.2), value: "\(days.drawn) \(days.root?.id ?? "")")
        }
        .modifier(ReadsAll())
        .onAppear { QuickLook.shared.close() }
        .onChange(of: files.changes, initial: true) { days.draw(files, ai) }
        .onChange(of: ai.blocks) { days.draw(files, ai) }
        .onChange(of: [files.scan?.date, ai.date]) { days.draw(files, ai) }
        .onChange(of: days.pick) { days.draw(files, ai) }
    }
}

/// For the pages that show more than files.
@MainActor func lastReading(_ files: FilesModel, _ ai: AIModel) -> LastReading {
    guard let scan = files.scan else { return files.isReading ? .going("\(count(files.seen, "file")) read") : .never }
    return files.isReading || ai.isReading ? .going("Reading") : .done(scan.date)
}

/// Next to the cat.
struct CalendarHead: View {
    @Environment(DaysModel.self) private var days
    @Environment(FilesModel.self) private var files
    @Environment(AIModel.self) private var ai
    @Environment(Model.self) private var model
    /// What is on screen: a day may be gone since it was opened.
    private var trail: [String] { Array(model.trail.prefix((days.root?.way(model.trail).count ?? 1) - 1)) }

    var body: some View {
        BlocksHead(page: .calendar, root: days.root, eyebrow: days.drawn == .large ? "100 MB or more, by arrival" : days.drawn == .old ? "Not opened for 6 months, by arrival" : "What is still here, by arrival day", summary: summary, words: Days.words, read: lastReading(files, ai), again: { files.readAgain(); ai.reload() }) {
            HStack(spacing: 12) {
                // Further in, it would lead out of the page: this month holds nothing old.
                if trail.isEmpty { Choice(options: Days.Pick.allCases.map { ($0, $0.rawValue) }, chosen: Binding { days.pick } set: { days.pick = $0 }) }
                HStack(spacing: 6) { step(-1, "Earlier", .leftArrow); step(1, "Later", .rightArrow) }.opacity(trail.count > 2 ? 0 : 1).accessibilityHidden(trail.count > 2)
            }
        }
    }

    private func step(_ by: Int, _ name: String, _ key: KeyEquivalent) -> some View {
        // Asked again at the click: SwiftUI may keep the first action of a shortcut.
        func next() -> (year: String, trail: [String])? { days.root.flatMap { Days.step(by, from: trail, year: $0.id, in: days.years ?? []) } }
        let isLast = next() == nil
        return Button { if let next = next() { days.year = next.year; model.open(next.trail) } } label: {
            IconView(.chevronRight).scaleEffect(x: Double(by)).frame(width: 30, height: 28).background(Theme.backdrop, in: .rect(cornerRadius: 8)).contentShape(.rect)
        }
        .buttonStyle(.plain).foregroundStyle(isLast ? Theme.secondary.opacity(0.4) : Theme.text).disabled(isLast)
        .keyboardShortcut(key, modifiers: .command).help("\(name) (⌘\(by < 0 ? "←" : "→"))").accessibilityLabel(name)
    }

    /// "44 GB added or updated. 32 GB is no longer used."
    private func summary(_ block: Block) -> [String] {
        let size = brief(block.bytes)
        if days.drawn != .all {
            let years = days.years ?? [], unused = block.sizes[.unused].map { "\(brief($0)) was not opened for 6 months." }
            return ["\(count(block.count, days.drawn == .large ? "large file" : "old file")), \(size)."] + [trail.isEmpty && years.count > 1 ? "\(brief(years.reduce(0) { $0 + $1.bytes })) in \(years.count) years." : days.drawn == .large ? unused : nil].compactMap { $0 }
        }
        let first = trail.count > 2 ? "\(count(block.count, block.noun)), \(size)." : "\(size) added or updated."
        guard let unused = block.sizes[.unused] else { return [first] }
        let much = unused == block.bytes ? "All of it" : brief(unused) == size ? "Nearly all of it" : brief(unused)
        return [first, "\(much) \(block.isPersonal ? "was not opened for 6 months" : "is no longer used")."]
    }
}
