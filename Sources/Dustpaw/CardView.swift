import SwiftUI

/// One thing to decide on: what it is, what it weighs, what changes once it is gone.
struct CardView: View {
    let row: Report.Row
    let kind: Report.Kind
    let scale: Double
    let height: CGFloat
    let canPick: Bool
    @Environment(Model.self) private var model
    @State private var isHovered = false

    static func id(_ kind: Report.Kind, _ row: Report.Row) -> String { "\(kind.rawValue)/\(row.name)" }

    private var isSmall: Bool { height < 130 }
    private var opens: Bool { (row.files?.count ?? 0) > 1 || row.about(kind) != nil && row.files?.isEmpty == false }
    private var picked: Double { canPick ? model.weight(of: row) : kind.goes ? row.bytes : 0 }
    private var isOn: Bool { canPick ? row.picks.contains(where: model.selection.contains) : kind.goes }

    var body: some View {
        VStack(alignment: .leading, spacing: isSmall ? 4 : 7) {
            HStack(spacing: 0) {
                CardArt(row: row, kind: kind, height: isSmall ? 29 : 33).grayscale(isOn || !kind.isWeighed ? 0 : 1).opacity(isOn || !kind.isWeighed ? 1 : 0.65)
                Spacer(minLength: 4)
                Figure(row: row, picked: canPick ? picked : row.bytes, size: isSmall ? 15 : 17)
            }
            .frame(height: isSmall ? 31 : 35)
            HStack(alignment: .firstTextBaseline, spacing: isSmall ? 5 : 7) {
                if canPick { PickBox(picks: row.picks, label: "\(row.name), \(bytes(row.bytes))").centeredOnText() }
                Text(row.name).font(.system(size: isSmall ? 12.5 : 13, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if opens {
                    Button(action: open) { IconView(.chevronRight).frame(width: 10).foregroundStyle(isHovered ? Theme.accent : Mood.Level.asleep.fill).contentShape(.rect.inset(by: -6)) }
                        .buttonStyle(.plain).centeredOnText().offset(x: isHovered ? 2 : 0).accessibilityLabel("More about \(row.name)")
                } else if let place {
                    Button { NSWorkspace.shared.activateFileViewerSelecting([place]) } label: { IconView(.folderOpen).foregroundStyle(isHovered ? Theme.accent : Mood.Level.asleep.fill).contentShape(.rect) }
                        .buttonStyle(.plain).centeredOnText().help("Show in Finder").accessibilityLabel("Show \(row.name) in Finder")
                }
            }
            if height >= 98, !detail.isEmpty {
                Text(detail).font(.system(size: isSmall ? 11.5 : 12)).foregroundStyle(Theme.secondary).lineLimit(3).padding(.top, isSmall ? -2 : -5)
            }
        }
        .padding(.horizontal, isSmall ? 11 : 14).padding(.vertical, isSmall ? 8 : 12)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        .background { Level(whole: kind.isWeighed ? row.bytes / scale : 0, picked: kind.isWeighed ? picked / scale : 0) }
        .clipShape(.rect(cornerRadius: 14))
        .background { RoundedRectangle(cornerRadius: 14).fill(Theme.raised).shadow(color: Theme.shadow.opacity(isHovered && acts ? 0.12 : 0.06), radius: isHovered && acts ? 9 : 4, y: isHovered && acts ? 6 : 3) }
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(canPick && isOn ? Color(hex: 0x3B8CFF).opacity(0.5) : isHovered && acts ? Color(hex: 0x3B8CFF).opacity(0.4) : Theme.text.opacity(0.1), lineWidth: canPick && isOn ? 1.5 : 1) }
        .contentShape(.rect(cornerRadius: 14))
        .onTapGesture { if opens { open() } else if canPick { model.toggle(row.picks) } }
        .onHover { isHovered = $0 }
        // A low card may cut its sentence.
        .help(isSmall ? detail : "")
        .anchorPreference(key: CardFrames.self, value: .bounds) { [Self.id(kind, row): $0] }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(canPick ? "" : [row.name, row.bytes > 0 ? bytes(row.bytes) : row.contents, detail].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    private var acts: Bool { opens || canPick }
    private func open() { model.card = Self.id(kind, row) }

    /// Before: what changes once it is gone. After: what it was.
    private var detail: String {
        // A refusal says why, and what Dustpaw never moves still says what to do.
        if kind == .removed || [.binned, .undone, .kept].contains(kind) && row.text.isEmpty, let files = row.files, !files.isEmpty { return files.count == 1 && files[0].name == row.name ? "" : files.map(\.name).joined(separator: ", ") }
        return row.text.isEmpty ? row.contents : row.text
    }
    private var place: URL? {
        guard !model.isOld, [.yours, .leftovers, .kept].contains(kind), let path = row.files?.first?.parts.first, path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }
}

extension Report.Kind {
    /// Blue goes or is gone, grey stays on the disk.
    var goes: Bool { [.removed, .binned, .safe, .notice].contains(self) }
    var isWeighed: Bool { [.safe, .notice, .leftovers, .removed, .binned, .undone, .kept, .yours].contains(self) }
}

extension Report {
    /// What a full card weighs.
    var heaviest: Double { max(blocks.flatMap(\.rows).map(\.bytes).max() ?? 0, 1) }
}

extension Model {
    func weight(of row: Report.Row) -> Double { (row.files ?? []).reduce(0) { selection.contains(.init(card: row.name, file: $1.name)) ? $0 + $1.bytes : $0 } }
}

private extension View {
    /// Next to 13 pt text, without moving its line.
    func centeredOnText() -> some View { alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4.5 } }
}

/// Where each card is, for the open one to grow from.
struct CardFrames: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) { value.merge(nextValue()) { $1 } }
}

/// A checkbox for several files: macOS draws the dash itself when only some of them are ticked.
struct PickBox: View {
    let picks: [Report.Pick]
    let label: String
    @Environment(Model.self) private var model
    var body: some View {
        if picks.contains(where: model.asking.contains) {
            // Git can take a second to say what would be lost.
            ProgressView().controlSize(.mini).frame(width: 14, height: 14).accessibilityLabel("Checking \(label)")
        } else {
            // Two sources say "some of them", whatever the number of files.
            let ticked = picks.count { model.selection.contains($0) }
            Toggle(sources: [Binding { ticked > 0 } set: { model.tick(picks, $0) }, Binding { ticked == picks.count } set: { _ in }], isOn: \.self) { Text(label) }
                .toggleStyle(.checkbox).labelsHidden().tint(Theme.accent)
        }
    }
}

/// "5.98 GB of 6.69 GB" once part of the card is left out.
private struct Figure: View {
    let row: Report.Row
    let picked: Double
    let size: CGFloat
    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            let isPartial = picked > 0 && picked < row.bytes - 0.5
            if row.bytes > 0 { Text(bytes(isPartial ? picked : row.bytes)).font(.system(size: size, weight: .semibold)).tracking(-0.3).monospacedDigit().contentTransition(.numericText()) }
            else if !row.contents.isEmpty { Text(row.contents).font(Theme.caption).foregroundStyle(Theme.secondary) }
            if isPartial { Text("of \(bytes(row.bytes))").font(.system(size: 11)).foregroundStyle(Theme.secondary) }
        }
        .lineLimit(1).fixedSize()
        .animation(.easeOut(duration: 0.2), value: picked)
    }
}

/// The card fills up from the bottom with its weight: grey for all of it, blue for what goes.
private struct Level: View {
    let whole: Double, picked: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color.clear
                fill(whole, geo.size.height, Color(light: 0xF1F4F7, dark: 0x34373C), Color(light: 0xE6EBF1, dark: 0x34373C))
                fill(picked, geo.size.height, Color(light: 0xE0EDFF, dark: 0x1F3A5F), Color(light: 0xCFE3FF, dark: 0x1F3A5F))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: picked)
        .accessibilityHidden(true)
    }
    private func fill(_ part: Double, _ height: CGFloat, _ top: Color, _ bottom: Color) -> some View {
        LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom).frame(height: part > 0 ? max(3, height * min(1, part)) : 0)
    }
}

// MARK: files

/// Up to three sheets, or the icon of a setting.
private struct CardArt: View {
    let row: Report.Row
    let kind: Report.Kind
    let height: CGFloat
    var body: some View {
        if let files = row.files, !files.isEmpty {
            HStack(spacing: -5) { ForEach(files.prefix(3)) { FileSheet(file: $0, card: row.name, height: height) } }
        } else {
            IconView(Icon.of(row.name)).foregroundStyle(kind == .aside ? Theme.secondary : Theme.accent)
                .frame(width: height - 3, height: height - 3).background(kind == .aside ? Theme.backdrop : Theme.selection, in: .rect(cornerRadius: 9))
        }
    }
}

/// A sheet with a folded corner: what goes is a file, not the app whose logo it carries.
struct FileSheet: View {
    let file: Report.File
    /// Without an app's logo.
    let icon: Icon
    var height: CGFloat = 33

    init(file: Report.File, icon: Icon, height: CGFloat) { self.file = file; self.icon = icon; self.height = height }
    init(file: Report.File, card: String, height: CGFloat) { self.init(file: file, icon: .of(card), height: height) }

    var body: some View {
        ZStack {
            Paper().fill(LinearGradient(colors: [Color(light: 0xFFFFFF, dark: 0x43474D), Color(light: 0xF3F7FC, dark: 0x43474D)], startPoint: .top, endPoint: .bottom))
            Fold().fill(Color(light: 0xCBDAEC, dark: 0x6A7079))
            Group {
                if let logo = Logo.of(file.parts) { Image(nsImage: logo).resizable().interpolation(.high).frame(width: height * 0.52, height: height * 0.52) } else { IconView(icon, size: height > 44 ? height * 0.5 : min(icon.size, icon.size * height / 33)).foregroundStyle(Theme.accent) }
            }
            .padding(.top, height * 0.17)
        }
        .frame(width: height * 0.79, height: height)
        .compositingGroup()
        .shadow(color: Theme.shadow.opacity(0.45), radius: 0.5).shadow(color: Theme.shadow.opacity(0.14), radius: 2, y: 1.5)
        .accessibilityHidden(true)
    }

    private struct Paper: Shape {
        func path(in rect: CGRect) -> Path {
            let cut = rect.width * 0.32, r = rect.width * 0.12
            var p = Path()
            p.move(to: CGPoint(x: r, y: 0)); p.addLine(to: CGPoint(x: rect.maxX - cut, y: 0)); p.addLine(to: CGPoint(x: rect.maxX, y: cut))
            p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: 0, y: rect.maxY), radius: r)
            p.addArc(tangent1End: CGPoint(x: 0, y: rect.maxY), tangent2End: .zero, radius: r)
            p.addArc(tangent1End: .zero, tangent2End: CGPoint(x: rect.maxX, y: 0), radius: r)
            p.closeSubpath()
            return p
        }
    }
    private struct Fold: Shape {
        func path(in rect: CGRect) -> Path {
            let cut = rect.width * 0.32
            return Path { $0.addLines([CGPoint(x: rect.maxX - cut, y: 0), CGPoint(x: rect.maxX, y: cut), CGPoint(x: rect.maxX - cut, y: cut)]); $0.closeSubpath() }
        }
    }
}

/// The icon of the app a file belongs to, when it is on this Mac.
@MainActor enum Logo {
    private static let ids = [
        "Arc": "company.thebrowser.Browser", "Dia": "company.thebrowser.dia", "Chrome": "com.google.Chrome", "Firefox": "org.mozilla.firefox", "Safari": "com.apple.Safari", "Brave": "com.brave.Browser",
        "Edge": "com.microsoft.edgemac", "Vivaldi": "com.vivaldi.Vivaldi", "Opera": "com.operasoftware.Opera", "Chromium": "org.chromium.Chromium", "VS Code": "com.microsoft.VSCode", "Cursor": "com.todesktop.230313mzl4w4u92", "Grok Build": "com.todesktop.230313mzl4w4u92",
        "Xcode": "com.apple.dt.Xcode", "Docker": "com.docker.docker", "Maps": "com.apple.Maps", "macOS Help": "com.apple.helpviewer", "Terminal": "com.apple.Terminal", "Crash reports": "com.apple.Console",
    ]
    private static var known: [[String]: NSImage?] = [:]

    static func of(_ parts: [String]) -> NSImage? {
        if let image = known[parts] { return image }
        let image = parts.lazy.compactMap(app).first.map { NSWorkspace.shared.icon(forFile: $0.path) }
        known[parts] = .some(image)
        return image
    }
    private static func app(_ part: String) -> URL? {
        if let id = ids[part] ?? (part.contains(".") && !part.contains("/") ? part : nil) { return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
        let app = URL(fileURLWithPath: "/Applications/\(part).app")
        return !part.contains("/") && FileManager.default.fileExists(atPath: app.path) ? app : nil
    }
}

extension Icon {
    /// For a card without an app's logo.
    static func of(_ card: String) -> Icon { cards[card] ?? .package }
    private static let cards: [String: Icon] = [
        "Browser caches": .externalLink, "App caches": .layers, "macOS caches": .laptop, "Logs and crash reports": .activity, "Developer caches": .terminal, "Files in the Trash": .trash, "Recent items list": .timer, "Other files": .folderOpen,
        "Docker data": .database, "OrbStack data": .database, "AI agent worktrees": .layers, "Finished copies": .copy, "Temporary folders": .clock, "Unsaved drafts": .clock, "Build files": .box, "iPhone simulators": .laptop,
        "File previews": .folderOpen, "Saved windows": .layoutDashboard, "Website addresses": .externalLink, "Mail, Safari and Messages": .database, "USB and network drives": .cable, "Hidden settings": .eyeOff, "Network connection": .wifi,
        "Folder access": .lockSolid, "Spotlight search": .search, "Search rules": .list, "macOS upkeep": .laptop, "Finder favorites": .star, "Disk check": .hardDrive, "Login items": .arrowUp, "Download history": .arrowDown,
        "Background programs": .cpu, "Notifications": .info, "Usage data": .pieChart, "App settings": .layers,
    ]
}

// MARK: the open card

/// The card, grown from its place, with a line per file.
struct OpenCard: View {
    let row: Report.Row
    let kind: Report.Kind
    let canPick: Bool
    let scale: Double
    /// The card it comes from, and the room there is.
    let origin: CGRect
    let room: CGSize
    @Environment(Model.self) private var model
    @Environment(\.colorScheme) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOpen = false
    @State private var places: [Report.Pick: [String]] = [:]
    @AccessibilityFocusState private var isRead: Bool

    private var files: [Report.File] { row.files ?? [] }
    private static let title: CGFloat = 17
    private static let line = 42.0, gap = 4.0, visible = 8
    private var width: CGFloat { min(origin.width * 2 + 12, room.width - 32) }
    private func height(of text: String) -> CGFloat {
        text.isEmpty ? 0 : ceil((text as NSString).boundingRect(with: CGSize(width: width - 28, height: 200), options: .usesLineFragmentOrigin, attributes: [.font: NSFont.systemFont(ofSize: 12)]).height)
    }
    private var textHeight: CGFloat {
        guard let about = row.about(kind) else { return height(of: row.text) }
        let why: CGFloat = height(of: about.why), after: CGFloat = height(of: about.after), titles: CGFloat = 2 * Self.title
        return why + after + titles + 16
    }

    private var frame: CGRect {
        // One sum at a time: Swift 6.0 gives up on all of it at once.
        let text: CGFloat = textHeight == 0 ? 0 : textHeight + 2
        let lines: CGFloat = CGFloat(min(files.count, Self.visible)) * CGFloat(Self.line + Self.gap)
        let height: CGFloat = min(86 + text + lines, room.height - 28)
        return CGRect(x: max(16, min(origin.minX, room.width - width - 16)), y: max(14, min(origin.minY, room.height - height - 14)), width: width, height: height)
    }

    var body: some View {
        let frame = frame
        ZStack(alignment: .topLeading) {
            Theme.shadow.opacity(isOpen ? (look == .dark ? 0.35 : 0.08) : 0).contentShape(.rect).onTapGesture(perform: close).accessibilityHidden(true)
            content
                .frame(width: frame.width, height: frame.height, alignment: .topLeading)
                .background(alignment: .topLeading) { Level(whole: row.bytes / scale, picked: (canPick ? model.weight(of: row) : kind.goes ? row.bytes : 0) / scale).frame(height: origin.height).opacity(isOpen ? 0 : 1) }
                .background(Theme.raised)
                .clipShape(Reveal(progress: isOpen || reduceMotion ? 1 : 0, from: origin.offsetBy(dx: -frame.minX, dy: -frame.minY)))
                .compositingGroup()
                .shadow(color: Theme.shadow.opacity(0.4), radius: 0.5).shadow(color: Theme.shadow.opacity(isOpen ? 0.22 : 0), radius: 17, y: 14)
                .opacity(isOpen || !reduceMotion ? 1 : 0)
                .offset(x: frame.minX, y: frame.minY)
        }
        .background { Button("Close", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).accessibilityAction(.escape, close)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.34, bounce: 0.12)) { isOpen = true }
            isRead = true
            if let report = model.report, !model.isOld { places = report.places(isPending: report.id == model.pending(report.action)?.id) }
        }
    }

    private func close() {
        withAnimation(.easeIn(duration: reduceMotion ? 0.12 : 0.18)) { isOpen = false } completion: { model.card = nil }
    }

    /// The sentence of the card gives way to the whole explanation.
    @ViewBuilder private var text: some View {
        if let about = row.about(kind) {
            let titles = Report.Row.titles(kind)
            VStack(alignment: .leading, spacing: 8) { half(titles.why, about.why); half(titles.after, about.after) }
                .padding(.top, 4).opacity(isOpen ? 1 : 0)
                .background(alignment: .topLeading) { if !isOpen { Text(row.text).font(Theme.caption).foregroundStyle(Theme.secondary).frame(width: origin.width - 28, alignment: .leading).accessibilityHidden(true) } }
        } else if !row.text.isEmpty {
            Text(row.text).font(Theme.caption).foregroundStyle(Theme.secondary)
        }
    }
    private func half(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 12, weight: .medium)).frame(height: Self.title, alignment: .topLeading)
            Text(text).font(Theme.caption).foregroundStyle(Theme.secondary).frame(height: height(of: text), alignment: .topLeading)
        }
        .accessibilityElement(children: .combine)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                CardArt(row: row, kind: kind, height: 33)
                Spacer()
                // Follows the edge of the card while it grows.
                Figure(row: row, picked: canPick ? model.weight(of: row) : row.bytes, size: 17).offset(x: isOpen || reduceMotion ? 0 : origin.width - width)
            }
            .frame(height: 35)
            HStack(spacing: 7) {
                if canPick { PickBox(picks: row.picks, label: "\(row.name), \(bytes(row.bytes))") }
                Text(row.name).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader).accessibilityFocused($isRead)
            }
            .frame(height: 17).padding(.top, 7)
            text.frame(height: textHeight, alignment: .topLeading).padding(.top, textHeight == 0 ? 0 : 2)
            ScrollView {
                let canGo = row.canGo
                // Only the lines in sight: all of them at once froze the app on a card of hundreds of files.
                LazyVStack(spacing: Self.gap) { ForEach(files) { FileLine(file: $0, row: row, paths: places[.init(card: row.name, file: $0.name)] ?? [], canPick: canPick && (!canGo || $0.canGo == true), share: $0.bytes / max(files[0].bytes, 1)) } }
            }
            .scrollBounceBehavior(.basedOnSize)
            .opacity(isOpen ? 1 : 0)
            .padding(.top, 9).padding(.horizontal, -6)
        }
        .padding(.top, 12).padding(.horizontal, 14).padding(.bottom, 8)
    }
}

private struct FileLine: View {
    let file: Report.File
    let row: Report.Row
    /// Where it is, the heaviest first.
    let paths: [String]
    let canPick: Bool
    /// Against the heaviest of the card.
    let share: Double
    @Environment(Model.self) private var model
    @State private var isHovered = false

    private var pick: Report.Pick { .init(card: row.name, file: file.name) }
    private var isOn: Bool { canPick && model.selection.contains(pick) }

    /// One window: what is next to the heaviest, or the folder above when it is gone.
    private func show() {
        let folder = (paths[0] as NSString).deletingLastPathComponent, there = paths.filter { ($0 as NSString).deletingLastPathComponent == folder && FileManager.default.fileExists(atPath: $0) }
        let shown = there.isEmpty ? Array(Item.above(paths[0]).filter(FileManager.default.fileExists).prefix(1)) : there
        NSWorkspace.shared.activateFileViewerSelecting(shown.map { URL(fileURLWithPath: $0) })
    }

    var body: some View {
        HStack(spacing: 10) {
            if canPick { PickBox(picks: [pick], label: "\(file.name), \(bytes(file.bytes))") }
            FileSheet(file: file, card: row.name, height: 27)
            Text(file.name).font(Theme.label).lineLimit(1).truncationMode(.middle).accessibilityHidden(canPick)
            Spacer(minLength: 8)
            Text(file.bytes > 0 ? bytes(file.bytes) : "").font(Theme.figure).accessibilityHidden(canPick)
            if !paths.isEmpty {
                Button(action: show) { IconView(.folderOpen).foregroundStyle(isHovered ? Theme.accent : Mood.Level.asleep.fill).contentShape(.rect.inset(by: -8)) }
                    .buttonStyle(.plain).help("Show in Finder").accessibilityLabel("Show \(file.name) in Finder")
            }
        }
        .padding(.horizontal, 10).frame(height: 42)
        .background(alignment: .leading) { GeometryReader { geo in (isOn ? Color(light: 0xD6E7FF, dark: 0x1F3A5F) : Color(light: 0xE6EBF1, dark: 0x34373C)).frame(width: file.bytes > 0 ? max(4, geo.size.width * share) : 0) } }
        .background(Theme.backdrop)
        .clipShape(.rect(cornerRadius: 9))
        .overlay { if isHovered, canPick { RoundedRectangle(cornerRadius: 9).strokeBorder(Color(hex: 0x3B8CFF).opacity(0.33)) } }
        .contentShape(.rect)
        .onTapGesture { if canPick { model.toggle([pick]) } }
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.2), value: isOn)
        .accessibilityElement(children: canPick ? .contain : .combine)
    }
}

/// From the card's own place to the full size.
private struct Reveal: Shape {
    var progress: Double
    let from: CGRect
    var animatableData: Double { get { progress } set { progress = newValue } }
    func path(in rect: CGRect) -> Path {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * progress }
        return Path(roundedRect: CGRect(x: mix(from.minX, 0), y: mix(from.minY, 0), width: mix(from.width, rect.width), height: mix(from.height, rect.height)), cornerRadius: 14)
    }
}
