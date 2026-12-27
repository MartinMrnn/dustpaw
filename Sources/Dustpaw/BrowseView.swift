import SwiftUI

/// One line of a list, whatever it stands for.
struct Entry: Identifiable, Equatable {
    let id: String
    let name: String
    /// Under the name.
    var detail = ""
    /// The middle column, and what sorts it.
    var value = "–"
    var order = -Double.infinity
    /// Nil as long as it is not known.
    var size: Double?
    /// The filters it answers to.
    var filters: Set<String> = []
    /// The app whose icon it wears.
    var app: String?
    /// The file whose picture to show.
    var file: String?
    /// Who uses it: their logos, at the end of the name.
    var tools: [Tool] = []
    /// Something here is worth a look.
    var isFlagged = false
    /// Whether its line has a way out, and what it is called.
    var canLeave = false
    var leaving = "Move to Trash"

    /// What it says, logos included.
    var words: [String] { [name, detail] + tools.map(\.rawValue) }
}

/// A page made of a list and the details of one line. It knows nothing about files.
struct Listing {
    enum Column { case name, value, size }
    struct Notice { let text: String; var link: String?; var url: URL? }
    struct Empty { let icon: Icon; let title: String; var text = "" }

    /// Empty when the page says it already.
    var title = ""
    var summary = ""
    /// Name of the middle column.
    let value: String
    var sort = Column.size
    var isAscending = false
    var filters: [String] = []
    /// What a filter without a line lacks: "No hidden files", "No agents".
    var things = "files"
    var notice: Notice?
    let empty: Empty
    /// While there is nothing to show yet: what is going on.
    var progress: (title: String, text: String)?
    var entries: [Entry] = []

    /// What is left of the entries, in order. Without a value or a size, last.
    func shown(search: String, filter: String?, flaggedOnly: Bool = false, by column: Column, ascending: Bool) -> [Entry] {
        let words = search.trimmingCharacters(in: .whitespaces)
        let kept = entries.filter { entry in
            (!flaggedOnly || entry.isFlagged) && (filter.map(entry.filters.contains) ?? true)
                && (words.isEmpty || entry.words.contains { $0.localizedStandardContains(words) })
        }
        func isBefore(_ a: Entry, _ b: Entry) -> Bool {
            switch column {
            case .name: let order = a.name.localizedStandardCompare(b.name); return ascending ? order == .orderedAscending : order == .orderedDescending
            case .value, .size:
                let x = column == .value ? a.order : a.size ?? -.infinity, y = column == .value ? b.order : b.size ?? -.infinity
                if x == -.infinity || y == -.infinity { return x > y }
                return ascending ? x < y : x > y
            }
        }
        return kept.sorted(by: isBefore)
    }
}

/// `details` goes on the right: facts, then whatever the page has to add, then the buttons.
struct BrowseView<Details: View>: View {
    let listing: Listing
    /// Sends a line to the Trash.
    let remove: (Entry) -> Void
    @ViewBuilder let details: (Entry) -> Details

    @State private var search = ""
    @State private var filter: String?
    @State private var flaggedOnly = false
    @State private var column: Listing.Column
    @State private var isAscending: Bool
    @State private var selection: Entry.ID?
    /// The chosen line that left: it is chosen again if it comes back.
    @State private var left: Entry.ID?
    @Environment(\.openURL) private var openURL
    @Environment(\.sought) private var sought
    @Environment(\.updatesAsked) private var updatesAsked
    @FocusState private var isListFocused: Bool
    @FocusState private var isTyping: Bool
    /// The chosen line gets an outline as soon as the arrows are used.
    @State private var usesKeys = false

    init(_ listing: Listing, filter: String? = nil, remove: @escaping (Entry) -> Void = { _ in }, @ViewBuilder details: @escaping (Entry) -> Details) {
        self.listing = listing
        self.remove = remove
        self.details = details
        _filter = State(initialValue: filter)
        _column = State(initialValue: listing.sort)
        _isAscending = State(initialValue: listing.isAscending)
    }

    private var flagged: Int { listing.entries.filter(\.isFlagged).count }
    private var showsFlagged: Bool { flaggedOnly && flagged > 0 }
    private var isEmpty: Bool { listing.progress != nil || listing.entries.isEmpty }

    var body: some View {
        let shown = listing.shown(search: search, filter: filter, flaggedOnly: showsFlagged, by: column, ascending: isAscending)
        let selected = shown.first { $0.id == selection } ?? shown.first
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 0) {
                // Under the cat, both are next to it already.
                if !listing.title.isEmpty {
                    Text(listing.title).font(.system(size: 22, weight: .semibold)).padding(.horizontal, 10).accessibilityAddTraits(.isHeader)
                    Text(listing.summary).font(Theme.body).foregroundStyle(Theme.secondary).padding(.horizontal, 10).padding(.top, 2)
                }
                if !isEmpty { tools.padding(.top, listing.title.isEmpty ? 0 : 14) }
                if let notice = listing.notice { NoticeLine(text: notice.text, link: notice.link) { if let url = notice.url { openURL(url) } }.padding(.top, 10) }
                if !isEmpty, flagged > 0 { worthALook.padding(.top, 10) }
                if let progress = listing.progress {
                    Message(title: progress.title, text: progress.text) { ProgressView().controlSize(.small) }
                } else if listing.entries.isEmpty {
                    Message(title: listing.empty.title, text: listing.empty.text) { IconView(listing.empty.icon) }
                } else if shown.isEmpty {
                    Message(title: search.isEmpty ? "No \([(filter ?? "").lowercased(), listing.things].filter { !$0.isEmpty }.joined(separator: " "))" : "Nothing matches “\(search)”", text: "") { IconView(.search) }
                } else {
                    header.padding(.top, 10)
                    list(shown, selected: selected)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if !isEmpty, let selected {
                // One panel for all the lines: building it again for each one took most of the time of a click. What remembers something has its own `id`.
                ScrollViewReader { reader in
                    SideScroll {
                        VStack(alignment: .leading, spacing: 14) {
                            if let app = selected.app { AppIcon(path: app, size: 52) }
                            if let file = selected.file { let url = URL(fileURLWithPath: file); if url.isMarkdown { PagePicture(url: url).id(file) } else { FilePicture(url: url).id(file) } }
                            Text(selected.name).font(Theme.title).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                            details(selected).environment(\.isTyping, isTyping)
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading).id("top")
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onChange(of: selected.id) { reader.scrollTo("top", anchor: .top) }
                }
                .frame(width: 232)
                .background(Theme.backdrop, in: .rect(cornerRadius: 10))
            }
        }
        // The rows add 10 pt of their own: the text lines up with the title, the hover sticks out.
        .padding(.leading, 14).padding([.trailing, .bottom], 20).padding(.top, listing.title.isEmpty ? 0 : 20)
        .onAppear { isListFocused = true; if let sought { selection = sought } }
        // What was typed must not hide one.
        .onChange(of: updatesAsked, initial: true) { if updatesAsked > 0, listing.filters.contains(updateFilter) { (filter, search, flaggedOnly) = (updateFilter, "", false) } }
        .onChange(of: shown) { follow($0, $1) }
        // Without its last line, a filter goes away: it must not keep the page empty.
        .onChange(of: listing.filters) { _, filters in if let filter, !filters.contains(filter) { self.filter = nil } }
        .onChange(of: listing.progress == nil) { _, isDone in
            // The list was not there to take the focus before.
            if isDone { isListFocused = true; AccessibilityNotification.Announcement(listing.summary).post() }
        }
    }

    /// A chosen line that leaves gives its place to the next one.
    private func follow(_ old: [Entry], _ new: [Entry]) {
        func isThere(_ id: Entry.ID?) -> Bool { new.contains { $0.id == id } }
        if left != nil, isThere(left) { selection = left; left = nil }
        else if let index = old.firstIndex(where: { $0.id == selection }), !listing.entries.contains(where: { $0.id == selection }) {
            left = selection
            selection = old[index...].first { isThere($0.id) }?.id ?? new.last?.id
        }
    }

    private var worthALook: some View {
        let isOne = flagged == 1
        return NoticeLine(text: flaggedOnly ? (isOne ? "Showing the one worth a look." : "Showing the \(flagged) worth a look.") : (isOne ? "1 is worth a look." : "\(flagged) are worth a look."),
                          link: flaggedOnly ? "Show all" : isOne ? "Show it" : "Show them") {
            flaggedOnly.toggle()
            // As many lines as it says: nothing else may hide one.
            (filter, search, selection) = (nil, "", nil)
        }
    }

    private var tools: some View {
        // Tight on purpose: five filters fit on one line in the smallest window.
        HStack(spacing: 1) {
            HStack(spacing: 6) {
                IconView(.search).foregroundStyle(Theme.secondary)
                TextField("Search", text: $search).textFieldStyle(.plain).font(Theme.body).focused($isTyping)
            }
            .padding(.horizontal, 10).frame(minWidth: 90, maxWidth: 160, minHeight: 30, maxHeight: 30)
            .background(Theme.backdrop, in: .rect(cornerRadius: 8)).padding(.trailing, 6)
            if !listing.filters.isEmpty {
                pill("All", value: nil)
                ForEach(listing.filters, id: \.self) { pill($0, value: $0) }
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 10)
    }
    private func pill(_ title: String, value: String?) -> some View {
        Button { filter = value; flaggedOnly = false } label: {
            Text(title).font(.system(size: 12, weight: .medium)).fixedSize().padding(.horizontal, 7).frame(height: 28)
                .foregroundStyle(filter == value && !showsFlagged ? Mood.Level.busy.ink : Theme.secondary)
                .background(filter == value && !showsFlagged ? Theme.selection : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(filter == value && !showsFlagged ? .isSelected : [])
    }

    private var header: some View {
        HStack(spacing: 10) {
            title("Name", .name).frame(maxWidth: .infinity, alignment: .leading)
            title(listing.value, .value).frame(width: 102, alignment: .leading)
            title("Size", .size).frame(width: 74, alignment: .trailing)
            Color.clear.frame(width: 24)
        }
        .padding(.horizontal, 10).frame(height: 24)
    }
    private func title(_ text: String, _ own: Listing.Column) -> some View {
        Button { if column == own { isAscending.toggle() } else { column = own; isAscending = own == .name } } label: {
            HStack(spacing: 2) {
                Text(text).font(.system(size: 11, weight: column == own ? .semibold : .medium)).fixedSize()
                if column == own { Text(isAscending ? "↑" : "↓").font(.system(size: 11, weight: .semibold)) }
            }
            .foregroundStyle(column == own ? Theme.text : Theme.secondary).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort by \(text.lowercased())")
        .accessibilityValue(column == own ? (isAscending ? "Ascending" : "Descending") : "")
    }

    private func list(_ shown: [Entry], selected: Entry?) -> some View {
        ScrollViewReader { reader in
            SideScroll {
                LazyVStack(spacing: 2) {
                    ForEach(shown) { entry in
                        EntryRow(entry: entry, value: listing.value, isSelected: entry.id == selected?.id, isOutlined: usesKeys && isListFocused) { selection = entry.id; isListFocused = true; usesKeys = false } remove: { remove(entry) }
                            .equatable()
                    }
                }
                .padding(.bottom, 8)
            }
            .onAppear { if let sought { reader.scrollTo(sought, anchor: .center) } }
            .focusable().focused($isListFocused).focusEffectDisabled()
            .onKeyPress(.space, phases: .down) { _ in QuickLook.shared.toggle() ? .handled : .ignored }
            .onMoveCommand { direction in
                guard let index = shown.firstIndex(where: { $0.id == selected?.id }), direction == .up || direction == .down else { return }
                let next = shown[min(max(index + (direction == .down ? 1 : -1), 0), shown.count - 1)]
                selection = next.id
                usesKeys = true
                reader.scrollTo(next.id)
            }
        }
    }
}

/// The scroll bar stays in the margin on the right, away from what can be clicked. The content keeps its width even when macOS always shows the bar.
private struct SideScroll<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        GeometryReader { geo in
            ScrollView { content.frame(width: geo.size.width).frame(maxWidth: .infinity, alignment: .leading) }
                .padding(.trailing, -20)
        }
    }
}

private struct EntryRow: View, Equatable {
    let entry: Entry
    let value: String
    let isSelected: Bool
    let isOutlined: Bool
    let choose: () -> Void
    let remove: () -> Void
    @State private var isHovered = false

    /// What it does never changes: a new choice only draws the two lines it concerns, not all of them.
    nonisolated static func == (a: Self, b: Self) -> Bool { a.entry == b.entry && a.value == b.value && a.isSelected == b.isSelected && a.isOutlined == b.isOutlined }

    /// Chosen first: the details then show what leaves.
    private func leave() { choose(); remove() }

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 10) {
                if let app = entry.app { AppIcon(path: app, size: 28) }
                VStack(alignment: .leading, spacing: 1) {
                    // Cut in the middle: the end of a file name says what it is.
                    HStack(spacing: 6) {
                        Text(entry.name).font(Theme.label).foregroundStyle(Theme.text).truncationMode(.middle)
                        if entry.isFlagged { Circle().fill(Mood.Level.warning.fill).frame(width: 7, height: 7) }
                    }
                    // A path keeps its end, a project keeps its name.
                    if !entry.detail.isEmpty { Text(entry.detail).truncationMode(entry.tools.isEmpty ? .middle : .tail) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !entry.tools.isEmpty { ToolLogos(tools: entry.tools) }
                Text(entry.value).monospacedDigit().frame(width: 102, alignment: .leading)
                Text(entry.size.map { bytes($0) } ?? "–").monospacedDigit().frame(width: 74, alignment: .trailing)
                // Where the Trash shows up: nothing moves, nothing is covered.
                Color.clear.frame(width: 24)
            }
            .font(Theme.caption).foregroundStyle(Theme.secondary).lineLimit(1)
            .padding(.horizontal, 10).frame(height: 46)
            .background(isSelected ? Theme.selection : isHovered ? Theme.backdrop : .clear, in: .rect(cornerRadius: 8))
            .overlay { if isSelected, isOutlined { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.accent, lineWidth: 1.5) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).focusable(false)
        .overlay(alignment: .trailing) { if isHovered, entry.canLeave { TrashIcon(title: entry.leaving, action: leave).padding(.trailing, 12) } }
        .onHover { isHovered = $0 }
        .contextMenu { if entry.canLeave { Button(entry.leaving, action: leave) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((entry.words + [entry.isFlagged ? "worth a look" : ""]).filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue("\(value): \(entry.value), \(entry.size.map { bytes($0) } ?? "size not known yet")")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { choose() }
        .accessibilityActions { if entry.canLeave { Button(entry.leaving, action: leave) } }
    }
}

struct Message<Mark: View>: View {
    let title: String
    let text: String
    @ViewBuilder let mark: Mark
    var body: some View {
        VStack(spacing: 4) {
            mark.foregroundStyle(Theme.secondary).frame(width: 48, height: 48).background(Theme.backdrop, in: .circle).padding(.bottom, 8)
            Text(title).font(Theme.title)
            if !text.isEmpty { Text(text).font(Theme.body).foregroundStyle(Theme.secondary).monospacedDigit().frame(maxWidth: 340) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 60)
        .accessibilityElement(children: .combine)
    }
}

struct NoticeLine: View {
    let text: String
    let link: String?
    let action: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Text(text).font(Theme.caption).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, alignment: .leading)
            if let link {
                Button(link, action: action).buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent).fixedSize()
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Theme.backdrop, in: .rect(cornerRadius: 8))
    }
}

struct AppIcon: View {
    let path: String
    let size: Double
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: size, height: size).accessibilityHidden(true)
    }
}

// MARK: what goes in the details

/// Names on the left, values on the right.
struct Facts: View {
    let rows: [(name: String, value: String)]
    init(_ rows: [(name: String, value: String)]) { self.rows = rows }
    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 7) {
            ForEach(rows, id: \.name) { row in
                GridRow {
                    Text(row.name).foregroundStyle(Theme.secondary).frame(width: 76, alignment: .leading)
                    Text(row.value).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(Theme.caption)
    }
}

private struct TypingKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// In the search field, ⌘⌫ clears the text.
    var isTyping: Bool { get { self[TypingKey.self] } set { self[TypingKey.self] = newValue } }
}

struct FileButtons: View {
    let url: URL
    /// Nil when it should not be opened from here.
    var openTitle: String? = "Open"
    var open: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Called instead when the file is gone.
    var missing: () -> Void = {}
    /// Nil when it must stay.
    var remove: (() -> Void)?
    var removeTitle = "Move to Trash"
    @Environment(\.isTyping) private var isTyping

    var body: some View {
        VStack(spacing: 8) {
            if let openTitle { button(openTitle, .externalLink, open) }
            button("Show in Finder", .folderOpen) { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
            // What the key really sends: a button does not hear it with `.delete`.
            if let remove { button(removeTitle, .trash, kind: .danger) { _ in remove() }.keyboardShortcut(isTyping ? nil : KeyboardShortcut("\u{7F}")).help("\(removeTitle) (⌘⌫)") }
        }
    }
    private func button(_ title: String, _ icon: Icon, kind: ActionButtonStyle.Kind = .plain, _ action: @escaping (URL) -> Void) -> some View {
        Button { url.isThere ? action(url) : missing() } label: {
            HStack(spacing: 7) { IconView(icon); Text(title) }
        }
        .buttonStyle(ActionButtonStyle(kind: kind))
    }
}
