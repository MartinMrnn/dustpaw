import SwiftUI

/// Apps, Large files, Old files and Duplicates: what each one puts in the shared list.
struct FilesView: View {
    let page: Page
    @Environment(FilesModel.self) private var files
    @Environment(Trash.self) private var trash

    var body: some View {
        BrowseView(listing, remove: remove) { entry in
            if let app = files.apps?.first(where: { $0.path == entry.id }), page == .apps {
                Facts([("Version", app.version ?? "Unknown"), ("Size", bytes(Double(app.size))), ("Last opened", app.opened.map(date) ?? unknown), ("Added", added(app.path)), ("Where", files.folder(of: app.path))])
                if app.needsPassword { HowToDelete(where: "the Finder: macOS asks for your password") }
                FileButtons(url: URL(fileURLWithPath: app.path), missing: files.forgetMissing, remove: app.needsPassword ? nil : { remove(entry) })
            } else if let group = files.copies?.first(where: { $0[0].group == entry.id }), page == .duplicates {
                CopiesView(group: group).id(entry.id)
            } else if let item = (page == .large ? files.scan?.large : files.scan?.old)?.first(where: { $0.path == entry.id }) {
                Facts([("Kind", kind(item.path)), ("Size", bytes(Double(item.size))), ("Last change", date(item.changed)), ("Last opened", HomeScan.lastOpened(item.path).map(date) ?? unknown), ("Added", added(item.path)), ("Where", files.folder(of: item.path))])
                if item.isHidden { HiddenNote() }
                FileButtons(url: URL(fileURLWithPath: item.path), openTitle: HomeScan.canOpen(item.path) ? "Open" : nil, missing: files.forgetMissing) { remove(entry) }
            }
        }
        .id(page)
        // Not onAppear: from one Files page to another, this view stays.
        .onChange(of: page, initial: true) { QuickLook.shared.close(); files.open(page) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in files.comeBack(to: page) }
    }

    /// Not for the duplicates: there, one copy leaves, never the line.
    private func remove(_ entry: Entry) {
        let url = URL(fileURLWithPath: entry.id)
        if page == .apps, NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.resolvingSymlinksInPath().path == entry.id }) {
            trash.refuse("“\(entry.name)” is open. Quit it first.")
        } else {
            trash.move(entry.name, [url], risks: entry.filters.contains("Hidden") ? [hiddenRisk] : [])
        }
    }

    // MARK: the four lists

    private static let places = ["Visible", "Hidden"]
    private var listing: Listing {
        switch page {
        case .apps:
            let apps = files.apps ?? []
            return Listing(
                title: page.rawValue, summary: files.apps == nil ? "The apps on your Mac" : "\(count(apps.count, "app")), \(total(apps.map(\.size)))", value: "Last opened",
                empty: .init(icon: .appWindow, title: "No apps found"),
                progress: files.apps == nil ? ("Looking for your apps", "") : nil,
                entries: apps.map { app in
                    Entry(id: app.path, name: URL(fileURLWithPath: app.path).deletingPathExtension().lastPathComponent, detail: app.version.map { "Version \($0)" } ?? "",
                          value: app.opened.map { shortDay($0) } ?? "–", order: app.opened?.timeIntervalSince1970 ?? -.infinity, size: Double(app.size), app: app.path, canLeave: !app.needsPassword)
                })
        case .old:
            let old = files.scan?.old ?? []
            return Listing(
                title: page.rawValue, summary: old.isEmpty ? "Files not used for 6 months" : "\(count(old.count, "file")) not used for 6 months, \(total(old.map(\.size)))",
                value: "Last used", sort: .value, isAscending: true, filters: Self.places, notice: notice,
                empty: .init(icon: .clock, title: "No old files", text: "Files under 1 MB are not listed."),
                progress: reading("old files"), entries: old.map(entry))
        case .duplicates:
            let groups = files.copies ?? []
            return Listing(
                title: page.rawValue, summary: groups.isEmpty ? "Files you have more than once" : "\(count(groups.count, "file")) you have more than once",
                value: "Copies", filters: Self.places, notice: notice,
                empty: .init(icon: .copy, title: "No duplicates", text: "Files under 1 MB are not compared."),
                progress: reading("duplicates") ?? (files.copies == nil ? ("Looking for duplicates", "Comparing \(count(files.compared, "file"))") : nil),
                entries: groups.map { group in
                    var places: [String] = []
                    for place in group.map({ files.folder(of: $0.path) }) where !places.contains(place) { places.append(place) }
                    return Entry(id: group[0].group, name: name(group[0].path), detail: places.joined(separator: ", "), value: "\(group.count)", order: Double(group.count),
                                 size: Double(group[0].length), filters: [group.allSatisfy(\.isHidden) ? "Hidden" : "Visible"], file: group[0].path)
                })
        default:
            let large = files.scan?.large ?? []
            return Listing(
                title: page.rawValue, summary: large.isEmpty ? "The biggest files in your home folder" : "Your \(count(large.count, "biggest file")), \(total(large.map(\.size)))", value: "Last change", filters: Self.places, notice: notice,
                empty: .init(icon: .hardDriveMenu, title: "No large files", text: "Files under 1 MB are not listed."),
                progress: reading("large files"), entries: large.map(entry))
        }
    }
    private func entry(_ item: FileItem) -> Entry {
        let day = item.untouched ?? item.changed
        return Entry(id: item.path, name: name(item.path), detail: files.folder(of: item.path), value: shortDay(day), order: day.timeIntervalSince1970,
              size: Double(item.size), filters: [item.isHidden ? "Hidden" : "Visible"], file: item.path, canLeave: true)
    }
    private func reading(_ things: String) -> (title: String, text: String)? {
        files.scan == nil ? ("Looking for \(things)", "\(count(files.seen, "file")) checked") : nil
    }

    private var notice: Listing.Notice? { files.scan.flatMap { .init(refused: $0.refused, home: files.home) } }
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
        Facts([("Kind", kind(copy.path)), ("Size", "\(bytes(Double(copy.length))) each")])
        VStack(alignment: .leading, spacing: 2) {
            Text("\(group.count) identical copies").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary).padding(.bottom, 4)
            ForEach(group) { item in
                CopyRow(name: name(item.path), folder: files.folder(of: item.path), isSelected: item == copy) { chosen = item.path } remove: { remove(item) }
            }
        }
        if copy.isHidden { HiddenNote() }
        FileButtons(url: URL(fileURLWithPath: copy.path), openTitle: HomeScan.canOpen(copy.path) ? "Open" : nil, missing: files.forgetMissing) { remove(copy) }
    }

    private func remove(_ copy: FileItem) {
        guard copy.hasTwin(in: group) else {
            trash.refuse("“\(name(copy.path))” may be the last one: a copy has changed.")
            return files.compareAgain()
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
            .background { if isSelected { RoundedRectangle(cornerRadius: 7).fill(.white).shadow(color: Theme.text.opacity(0.1), radius: 1, y: 1) } }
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
func count(_ n: Int, _ thing: String) -> String { "\(n.formatted(.number.locale(english))) \(thing)\(n == 1 ? "" : "s")" }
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
private func added(_ path: String) -> String { values(path, [.addedToDirectoryDateKey])?.addedToDirectoryDate.map(date) ?? "Unknown" }

/// "Documents › School", starting from the home folder.
func place(of path: String, in home: URL) -> String {
    let folder = (path as NSString).deletingLastPathComponent
    guard folder.hasPrefix(home.path) else { return folder.split(separator: "/").joined(separator: " › ") }
    let inside = folder.dropFirst(home.path.count).split(separator: "/").joined(separator: " › ")
    return inside.isEmpty ? "Home folder" : inside
}
extension FilesModel { func folder(of path: String) -> String { place(of: path, in: home) } }
