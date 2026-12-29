import SwiftUI

/// Where everything is, then the largest files, and the ones that are there more than once.
struct FilesView: View {
    @Environment(FilesModel.self) private var files

    var body: some View {
        VStack(spacing: 10) {
            RefusedLine()
            ZStack {
                switch files.cut {
                case .all: PlacesView().transition(.opacity)
                case .large: large.transition(.opacity)
                case .twice: twice.transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: files.cut)
        }
        .modifier(ReadsAll())
        .onAppear { QuickLook.shared.close() }
    }
    @ViewBuilder private var large: some View {
        if files.large?.parts.isEmpty == true { Message(title: "Nothing to show", text: "No file takes 100 MB.") { IconView(.folderOpen) } }
        else { Awaited(root: files.large, coming: files.coming(.large)) { BlocksView(root: $0, words: { _ in FileBlocks.words }) { FilesList(block: $0, state: $1) } } }
    }
    @ViewBuilder private var twice: some View {
        let root = files.twice.flatMap { $0.count > 0 ? $0 : nil }
        if root == nil, files.twice != nil, !files.isComparing { Message(title: "Nothing is here twice", text: "Files under 1 MB are not compared.") { IconView(.copy) } }
        else { Awaited(root: root, coming: files.coming(.twice)) { BlocksView(root: $0, words: { _ in FileBlocks.twiceWords }) { block, _ in CopiesList(block: block) } } }
    }
}

/// Blocks that were awaited on this page keep their places until it is left.
private struct Awaited<Content: View>: View {
    let root: Block?
    let coming: Block
    @ViewBuilder let content: (Block) -> Content
    @State private var shape: Block?

    var body: some View {
        content(root.map { root in shape.map(root.placed) ?? root } ?? shape ?? coming)
            .onAppear { if root == nil { shape = coming } }
    }
}

/// The folders that could not be read.
struct RefusedLine: View {
    @Environment(FilesModel.self) private var files
    @Environment(\.openURL) private var openURL
    /// The page was opened before the reading: the line keeps its place until it is left.
    @State private var isAwaited = false
    var body: some View {
        Group {
            if let scan = files.scan, let notice = Listing.Notice(refused: scan.refused, home: files.home) {
                NoticeLine(text: notice.text, link: notice.link) { if let url = notice.url { openURL(url) } }
            } else if files.scan == nil, files.mayBeRefused {
                NoticeLine(text: " ", link: nil) {}.overlay(alignment: .leading) { Coming(width: 220, height: 9, radius: 4).padding(.leading, 10) }.onAppear { isAwaited = true }
            } else if isAwaited { NoticeLine(text: "macOS let Dustpaw read all your folders.", link: nil) {} }
        }
        .padding(.horizontal, 24)
    }
}

/// Next to the cat.
struct FilesHead: View {
    @Environment(FilesModel.self) private var files
    @Environment(AIModel.self) private var ai
    @Environment(MapModel.self) private var rooms
    @Environment(Model.self) private var model
    @Environment(\.isNarrow) private var isNarrow

    var body: some View {
        let root = files.root(rooms), eyebrow = switch files.cut { case .all: "What you keep on this Mac"; case .large: "Files of 100 MB or more"; case .twice: "The same content, whatever the name" }
        BlocksHead(page: .files, root: root ?? Self.empty, eyebrow: eyebrow, headline: Page.files.rawValue, summary: summary, words: words,
                   read: files.isComparing ? .going("Comparing \(count(files.compared, "file"))") : lastReading(files, ai), again: { files.readAgain(); ai.reload() }) {
            if model.trail.isEmpty {
                // In the three views, so that the choice stays under the pointer.
                (isNarrow ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))) {
                    Choice(options: FilesModel.Cut.allCases.map { ($0, $0.rawValue) }, chosen: Binding { files.cut } set: { files.cut = $0 })
                    update.environment(\.isNarrow, true)
                }
            } else if let block = root?.way(model.trail).last, block.id == FileBlocks.apps || block.parts.contains(where: { $0.id == FileBlocks.apps }) { update }
        }
    }
    private var update: some View {
        UpdateButton(apps: files.apps ?? []) {
            let cut = files.cut, trail = [Room.applications.rawValue, FileBlocks.apps]
            guard cut != .all else { return model.open(trail, onlyUpdates: true) }
            files.cut = .all
            model.visit(.files, trail, onlyUpdates: true) { files.cut = cut }
        }
    }
    private static let empty = Block(id: "files", name: Page.files.rawValue, things: [])
    /// On the places themselves, only the blue stands for something.
    private static let blue = BlockWords(names: [.unused: FileBlocks.words.names[.unused]!], labels: [:])
    private func words(_ block: Block?) -> BlockWords {
        switch files.cut { case .all: model.trail.isEmpty ? Self.blue : Days.words(block); case .large: FileBlocks.words; case .twice: FileBlocks.twiceWords }
    }

    private func summary(_ block: Block) -> [String] {
        if files.cut == .twice {
            guard files.copies != nil, !files.isComparing else { return ["Looking for files that are there more than once."] }
            return block.count == 0 ? ["Nothing is there twice."] : ["\(count(block.count, block.noun)) \(block.count == 1 ? "is" : "are") there more than once.", "\(brief(block.bytes)) of extra copies."]
        }
        guard let map = rooms.map, files.scan != nil else { return ["Looking at your files, from 1 MB up."] }
        guard files.cut == .large || !model.trail.isEmpty else {
            // What belongs to AI and dev is counted there.
            let unused = map.root.parts.flatMap(\.parts).filter(\.isPersonal).reduce(0) { $0 + ($1.sizes[.unused] ?? 0) }
            return [unused > 0 ? "\(brief(unused)) was not opened for 6 months." : "Where everything is."]
        }
        let size = "\(count(block.count, block.noun)), \(brief(block.bytes)).", unused = block.sizes[.unused].map { "\(brief($0)) \(block.isPersonal || files.cut == .large ? "was not opened for 6 months" : "is no longer used")." }
        return [size] + [unused].compactMap { $0 }
    }
}

/// One line for each file, whatever the number of its copies.
private struct CopiesList: View {
    let block: Block
    @Environment(FilesModel.self) private var files

    var body: some View {
        let wanted = Set(block.things), groups = (files.copies ?? []).filter { wanted.contains($0[0].group) }
        BrowseView(Listing(value: "Copies", empty: .init(icon: .copy, title: "Nothing left here"),
                           entries: groups.map { group in
                               var places: [String] = []
                               for place in group.map({ files.folder(of: $0.path) }) where !places.contains(place) { places.append(place) }
                               return Entry(id: group[0].group, name: name(group[0].path), detail: places.joined(separator: ", "), value: "\(group.count)", order: Double(group.count), size: Double(group[0].length), file: group[0].path)
                           })) { entry in
            if let group = files.copies?.first(where: { $0[0].group == entry.id }) { CopiesView(group: group).id(entry.id) }
        }
    }
}

/// The last page: the files or the apps of one block.
struct FilesList: View {
    let block: Block
    let state: Block.State?
    @Environment(\.sought) private var sought
    @Environment(FilesModel.self) private var files
    @Environment(AIModel.self) private var ai
    @Environment(Trash.self) private var trash

    private var isApps: Bool { block.id == FileBlocks.apps }

    var body: some View {
        BrowseView(listing, filter: state.flatMap { FileBlocks.words.names[$0] }, remove: remove) { entry in
            if isApps, let app = files.apps?.first(where: { $0.path == entry.id }) {
                Facts([("Version", app.version ?? "Unknown"), ("Size", bytes(Double(app.size))), ("Last opened", app.opened.map(date) ?? unknown), ("Last change", date(app.changed)), ("Where", files.folder(of: app.path))] + (updateWords(app, ai.newest).map { [("Updates", $0)] } ?? []))
                if app.newer(ai.newest) != nil { AppUpdate(path: app.path) }
                if app.needsPassword { HowToDelete(where: "the Finder: macOS asks for your password") }
                FileButtons(url: URL(fileURLWithPath: app.path), missing: { files.forget([app.path]) }, remove: app.needsPassword ? nil : { remove(entry) })
            } else if let item = files.items.first(where: { $0.path == entry.id }) {
                Facts([("Kind", kind(item.path)), ("Size", bytes(Double(item.size)))] + dates(item) + [("Where", files.folder(of: item.path))]
                    + (item.origin.flatMap { origin in if case .site(let name) = origin { [("From", name)] } else { nil } } ?? []))
                if item.isHidden { HiddenNote() }
                FileButtons(url: URL(fileURLWithPath: item.path), openTitle: HomeScan.canOpen(item.path) ? "Open" : nil, missing: { files.forget([item.path]) }) { remove(entry) }
            }
        }
    }

    private func remove(_ entry: Entry) {
        let url = URL(fileURLWithPath: entry.id)
        // Once it quits, nobody is left to move it.
        if isApps, entry.id == Bundle.main.bundleURL.resolvingSymlinksInPath().path {
            trash.refuse("“\(entry.name)” is open. Quit it first.")
        } else if isApps {
            trash.move(app: entry.name, url)
        } else {
            trash.move(entry.name, [url], risks: files.items.first { $0.path == entry.id }?.isHidden == true ? [hiddenRisk] : [])
        }
    }

    // MARK: the lists

    /// shortcut: the biggest 500 of a block, all of them when someone asks for a longer list.
    private static let most = 500
    private var listing: Listing {
        let limit = FileBlocks.limit(), names = FileBlocks.words.names
        let wanted = Set(block.things.prefix(Self.most) + block.things.filter { $0 == sought })
        let filters = Block.State.allCases.filter { block.counts[$0] != nil }.compactMap { names[$0] }
        if isApps {
            let isLate = (files.apps ?? []).contains { wanted.contains($0.path) && $0.newer(ai.newest) != nil }
            return Listing(value: "Last opened", filters: (filters.count > 1 ? filters : []) + (isLate ? [updateFilter] : []), things: "apps", empty: .init(icon: .appWindow, title: "No apps found"), entries: (files.apps ?? []).filter { wanted.contains($0.path) }.map { app in
                Entry(id: app.path, name: URL(fileURLWithPath: app.path).deletingPathExtension().lastPathComponent, detail: app.version.map { own in "Version \(own)" + (app.newer(ai.newest).map { " → \($0)" } ?? "") } ?? "",
                             value: app.opened.map { shortDay($0) } ?? "–", order: app.opened?.timeIntervalSince1970 ?? -.infinity, size: Double(app.size), filters: Set([names[app.state(limit)], app.newer(ai.newest).map { _ in updateFilter }].compactMap { $0 }), app: app.path, canLeave: !app.needsPassword)
            })
        }
        return Listing(value: "Last used", filters: filters.count > 1 ? filters : [], empty: .init(icon: .folderOpen, title: "Nothing left here"), entries: files.items.filter { wanted.contains($0.path) }.map { item in
            Entry(id: item.path, name: name(item.path), detail: files.folder(of: item.path), value: shortDay(item.used), order: item.used.timeIntervalSince1970, size: Double(item.size),
                  filters: names[item.state(limit)].map { [$0] } ?? [], file: item.path, canLeave: true)
        })
    }
}

/// Apps update themselves: Dustpaw only opens the right place.
private struct AppUpdate: View {
    let path: String
    var body: some View {
        let isBought = URL(fileURLWithPath: path).appending(path: "Contents/_MASReceipt/receipt").isThere
        Button(isBought ? "Update in the App Store" : "Open it to update") { NSWorkspace.shared.open(isBought ? URL(string: "macappstore://showUpdatesPage")! : URL(fileURLWithPath: path)) }.buttonStyle(ActionButtonStyle(kind: .primary))
    }
}

extension Listing.Notice {
    /// Never call a page empty without saying what was left out.
    init?(refused: [HomeScan.Refusal], home: URL) {
        guard !refused.isEmpty else { return nil }
        let names = refused.map { URL(fileURLWithPath: $0.path).deletingPathExtension().lastPathComponent }
        let text = names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " and \(names.count - 3) more" : "")
        guard refused.contains(where: \.isProtected) else { self.init(text: "No access to \(text)."); return }
        let pane = refused.allSatisfy { FilesModel.asked(in: home).contains($0.path) } ? "Privacy_FilesAndFolders" : "Privacy_AllFiles"
        self.init(text: "macOS blocks access to \(text).", link: "Open Settings", url: URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)"))
    }
}

/// The copies of one file. The buttons act on the chosen one.
private struct CopiesView: View {
    let group: [FileItem]
    @Environment(FilesModel.self) private var files
    @Environment(Trash.self) private var trash
    @State private var chosen: String?

    var body: some View {
        let copy = group.first { $0.path == chosen } ?? group[0]
        Facts([("Kind", kind(copy.path)), ("Size", "\(bytes(Double(copy.length))) each")] + dates(copy))
        VStack(alignment: .leading, spacing: 2) {
            Text("\(group.count) identical copies").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary).padding(.bottom, 4)
            ForEach(group) { item in
                CopyRow(name: name(item.path), folder: files.folder(of: item.path), isSelected: item == copy) { chosen = item.path } remove: { remove(item) }
            }
        }
        if copy.isHidden { HiddenNote() }
        FileButtons(url: URL(fileURLWithPath: copy.path), openTitle: HomeScan.canOpen(copy.path) ? "Open" : nil, missing: { files.forget([copy.path]) }) { remove(copy) }
    }

    private func remove(_ copy: FileItem) {
        guard copy.hasTwin(in: group) else {
            trash.refuse("“\(name(copy.path))” may be the last one: a copy has changed.")
            return files.readAgain()
        }
        trash.move(name(copy.path), [URL(fileURLWithPath: copy.path)], risks: copy.isHidden ? [hiddenRisk] : [])
    }
}

private struct CopyRow: View {
    let name: String
    let folder: String
    let isSelected: Bool
    let choose: () -> Void
    let remove: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(Theme.label).truncationMode(.middle)
                Text(folder).font(Theme.caption).foregroundStyle(Theme.secondary).truncationMode(.middle)
            }
            .lineLimit(1).padding(.leading, 8).padding(.trailing, 36).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
            .background { if isSelected { RoundedRectangle(cornerRadius: 7).fill(Theme.chosen).shadow(color: Theme.shadow.opacity(0.1), radius: 1, y: 1) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) { if isHovered { TrashIcon(action: remove).padding(.trailing, 4) } }
        .onHover { isHovered = $0 }
        .contextMenu { Button("Move to Trash", action: remove) }
        .padding(.horizontal, -8)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: "Move to Trash", remove)
    }
}

private struct HiddenNote: View {
    var body: some View {
        Text("In a hidden folder, probably created by an app.").font(Theme.caption).foregroundStyle(Theme.secondary)
    }
}

/// In place of the button, when Dustpaw leaves it to another app.
struct HowToDelete: View {
    let place: String
    init(where place: String) { self.place = place }
    var body: some View { Text("To delete it, use \(place).").font(Theme.caption).foregroundStyle(Theme.secondary) }
}

// MARK: words

private let hiddenRisk = "An app put it in a hidden folder and may stop working without it."
let english = Locale(identifier: "en_US")
private let unknown = "Unknown"
private func name(_ path: String) -> String { (path as NSString).lastPathComponent }
func total(_ sizes: [Int]) -> String { bytes(Double(sizes.reduce(0, +))) }
func count(_ n: Int, _ thing: String) -> String {
    // "1 copy", "2 copies", but "2 days".
    let isY = n != 1 && thing.hasSuffix("y") && !"aeiou".contains(thing.dropLast().last ?? "a")
    return "\(n.formatted(.number.locale(english))) \(isY ? thing.dropLast() + "ies" : n == 1 ? thing : thing + "s")"
}
func date(_ date: Date) -> String { date.formatted(.dateTime.day().month().year().locale(english)) }
/// Short enough for a column; the year only when it is another one.
func shortDay(_ day: Date, now: Date = .now) -> String {
    let calendar = Calendar.current
    if calendar.isDate(day, inSameDayAs: now) { return "Today" }
    if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) { return "Yesterday" }
    return calendar.isDate(day, equalTo: now, toGranularity: .year) ? day.formatted(.dateTime.day().month().locale(english)) : date(day)
}
/// "August", with its year when it is another one.
func month(_ day: Date) -> String {
    let isThisYear = Calendar.current.isDate(day, equalTo: .now, toGranularity: .year)
    return day.formatted(isThisYear ? .dateTime.month(.wide).locale(english) : .dateTime.month(.wide).year().locale(english))
}
private func values(_ path: String, _ keys: Set<URLResourceKey>) -> URLResourceValues? { try? URL(fileURLWithPath: path).resourceValues(forKeys: keys) }
private func kind(_ path: String) -> String { values(path, [.localizedTypeDescriptionKey])?.localizedTypeDescription ?? "Unknown" }
/// When a file came, and when it last served: the same lines wherever there is one.
func dates(_ item: FileItem) -> [(name: String, value: String)] {
    let created = values(item.path, [.creationDateKey])?.creationDate.map(date) ?? unknown, added = added(item.path)
    // The same day most of the time.
    return [("Created", created)] + (added == created ? [] : [("Added", added)]) + [("Last change", date(item.changed)), ("Last opened", HomeScan.lastOpened(item.path).map(date) ?? unknown)]
}
private func added(_ path: String) -> String { values(path, [.addedToDirectoryDateKey])?.addedToDirectoryDate.map(date) ?? "Unknown" }

/// "Documents › School", starting from the home folder.
func place(of path: String, in home: URL) -> String {
    let folder = (path as NSString).deletingLastPathComponent
    guard folder.hasPrefix(home.path) else { return folder.split(separator: "/").joined(separator: " › ") }
    let inside = folder.dropFirst(home.path.count).split(separator: "/").joined(separator: " › ")
    return inside.isEmpty ? "Home folder" : inside
}
extension FilesModel { func folder(of path: String) -> String { place(of: path, in: home) } }
