import SwiftUI

/// Apps, Large files, Old files and Duplicates: what each one puts in the shared list.
struct FilesView: View {
    let page: Page
    @Environment(FilesModel.self) private var files

    var body: some View {
        BrowseView(listing) { entry in
            if let app = files.apps?.first(where: { $0.path == entry.id }), page == .apps {
                Facts([("Version", app.version ?? "Unknown"), ("Size", bytes(Double(app.size))), ("Last opened", app.opened.map(date) ?? unknown), ("Added", added(app.path)), ("Where", files.folder(of: app.path))])
                FileButtons(url: URL(fileURLWithPath: app.path), missing: files.forgetMissing)
            } else if let group = files.copies?.first(where: { $0[0].path == entry.id }), page == .duplicates {
                CopiesView(group: group)
            } else if let item = (page == .large ? files.scan?.large : files.scan?.old)?.first(where: { $0.path == entry.id }) {
                Facts([("Kind", kind(item.path)), ("Size", bytes(Double(item.size))), ("Last change", date(item.changed)), ("Last opened", HomeScan.lastOpened(item.path).map(date) ?? unknown), ("Added", added(item.path)), ("Where", files.folder(of: item.path))])
                if item.isHidden { HiddenNote() }
                FileButtons(url: URL(fileURLWithPath: item.path), openTitle: HomeScan.canOpen(item.path) ? "Open" : nil, missing: files.forgetMissing)
            }
        }
        .id(page)
        // Not onAppear: from one Files page to another, this view stays.
        .onChange(of: page, initial: true) { files.open(page) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in files.comeBack(to: page) }
    }

    // MARK: the four lists

    private static let places = ["Visible", "Hidden"]
    private var listing: Listing {
        switch page {
        case .apps:
            let apps = files.apps ?? []
            return Listing(
                title: page.rawValue, summary: files.apps == nil ? "Reading your Applications folders" : "\(count(apps.count, "app")), \(total(apps.map(\.size)))", value: "Last opened",
                empty: .init(icon: .appWindow, title: "No apps here", text: "Apps you add to your Applications folder show up here."),
                progress: files.apps == nil ? ("One moment", "Nothing is changed.") : nil,
                entries: apps.map { app in
                    Entry(id: app.path, name: URL(fileURLWithPath: app.path).deletingPathExtension().lastPathComponent, detail: app.version.map { "Version \($0)" } ?? "",
                          value: app.opened.map { shortDay($0) } ?? "–", order: app.opened?.timeIntervalSince1970 ?? -.infinity, size: Double(app.size), app: app.path)
                })
        case .old:
            let old = files.scan?.old ?? []
            return Listing(
                title: page.rawValue, summary: old.isEmpty ? "Files over 1 MB, untouched for 6 months or more" : "\(count(old.count, "file")) over 1 MB, untouched for 6 months or more, \(total(old.map(\.size)))",
                value: "Untouched since", sort: .value, isAscending: true, filters: Self.places, notice: notice,
                empty: .init(icon: .clock, title: "Nothing old here", text: "Every file over 1 MB in your home folder changed in the last 6 months."),
                progress: reading, entries: old.map(entry))
        case .duplicates:
            let groups = files.copies ?? []
            return Listing(
                title: page.rawValue, summary: groups.isEmpty ? "Files over 1 MB that exist more than once" : "\(count(groups.count, "file")) over 1 MB \(groups.count == 1 ? "exists" : "exist") more than once",
                value: "Copies", filters: Self.places, notice: notice,
                empty: .init(icon: .copy, title: "No duplicates", text: "No two files over 1 MB have the same content."),
                progress: reading ?? (files.copies == nil ? ("Comparing \(count(files.compared, "file"))", "They have the same size as another one. Nothing is changed.") : nil),
                entries: groups.map { group in
                    var places: [String] = []
                    for place in group.map({ files.folder(of: $0.path) }) where !places.contains(place) { places.append(place) }
                    return Entry(id: group[0].path, name: name(group[0].path), detail: places.joined(separator: ", "), value: "\(group.count)", order: Double(group.count),
                                 size: Double(group[0].length), filters: [group.allSatisfy(\.isHidden) ? "Hidden" : "Visible"])
                })
        default:
            let large = files.scan?.large ?? []
            return Listing(
                title: page.rawValue, summary: large.isEmpty ? "The biggest files in your home folder" : "Your \(count(large.count, "biggest file")), \(total(large.map(\.size)))", value: "Last change", filters: Self.places, notice: notice,
                empty: .init(icon: .hardDriveMenu, title: "Nothing over 1 MB", text: "Your home folder only holds small files."),
                progress: reading, entries: large.map(entry))
        }
    }
    private func entry(_ item: FileItem) -> Entry {
        let day = item.untouched ?? item.changed
        return Entry(id: item.path, name: name(item.path), detail: files.folder(of: item.path), value: shortDay(day), order: day.timeIntervalSince1970,
              size: Double(item.size), filters: [item.isHidden ? "Hidden" : "Visible"])
    }
    private var reading: (title: String, text: String)? {
        files.scan == nil ? ("\(files.seen.formatted(.number.locale(english))) files read", "This takes a few seconds. Nothing is changed.") : nil
    }

    private var notice: Listing.Notice? { files.scan.flatMap { .init(refused: $0.refused, home: files.home) } }
}

extension Listing.Notice {
    /// Never call a page empty without saying what was left out.
    init?(refused: [HomeScan.Refusal], home: URL) {
        guard !refused.isEmpty else { return nil }
        let names = refused.map { URL(fileURLWithPath: $0.path).deletingPathExtension().lastPathComponent }
        let text = names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " and \(names.count - 3) more" : "")
        guard refused.contains(where: \.isProtected) else { self.init(text: "Not included, you don’t have access: \(text)."); return }
        let pane = refused.allSatisfy { FilesModel.asked(in: home).contains($0.path) } ? "Privacy_FilesAndFolders" : "Privacy_AllFiles"
        self.init(text: "Not included, macOS blocked access: \(text).", link: "Open Settings", url: URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)"))
    }
}

/// The copies of one file. The buttons act on the chosen one.
private struct CopiesView: View {
    let group: [FileItem]
    @Environment(FilesModel.self) private var files
    @State private var chosen: String?

    var body: some View {
        let copy = group.first { $0.path == chosen } ?? group[0]
        Facts([("Kind", kind(copy.path)), ("Size", "\(bytes(Double(copy.length))) each")])
        VStack(alignment: .leading, spacing: 2) {
            Text("\(group.count) identical copies").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary).padding(.bottom, 4)
            ForEach(group) { item in
                Button { chosen = item.path } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name(item.path)).font(Theme.label).truncationMode(.middle)
                        Text(files.folder(of: item.path)).font(Theme.caption).foregroundStyle(Theme.secondary).truncationMode(.middle)
                    }
                    .lineLimit(1).padding(.horizontal, 8).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                    .background { if item == copy { RoundedRectangle(cornerRadius: 7).fill(.white).shadow(color: Theme.text.opacity(0.1), radius: 1, y: 1) } }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).padding(.horizontal, -8)
                .accessibilityAddTraits(item == copy ? .isSelected : [])
            }
        }
        if copy.isHidden { HiddenNote() }
        FileButtons(url: URL(fileURLWithPath: copy.path), openTitle: HomeScan.canOpen(copy.path) ? "Open" : nil, missing: files.forgetMissing)
    }
}

private struct HiddenNote: View {
    var body: some View {
        Text("It sits in a hidden folder: an app or a tool probably put it there.").font(Theme.caption).foregroundStyle(Theme.secondary)
    }
}

// MARK: words

let english = Locale(identifier: "en_US")
private let unknown = "macOS doesn’t know"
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
