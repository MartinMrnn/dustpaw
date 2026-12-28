import SwiftUI

/// A skill, an agent or instructions, cut in parts that can be drawn. macOS reads the Markdown; pictures are never fetched.
struct Markdown: Sendable {
    enum Kind: Equatable, Sendable { case title(Int), text, code, table, line, tag }
    struct Part: Identifiable, Sendable {
        let id: Int
        var kind = Kind.text
        var text = AttributedString()
        /// How many lists it is in, and what stands before it.
        var depth = 0, mark: String?
        var isQuote = false
        /// Of a table, its titles first.
        var rows: [[AttributedString]] = []
    }
    /// What its tool reads on top of the text.
    private(set) var settings: [(name: String, value: String)] = []
    private(set) var parts: [Part] = []
    private(set) var isCut = false

    /// shortcut: the first 200 KB, all of it when a skill is longer than a book.
    private static let most = 200_000
    init?(file: URL) {
        guard !file.isElsewhere, let handle = try? FileHandle(forReadingFrom: file), let data = try? handle.read(upToCount: Self.most + 1) else { return nil }
        self.init(String(decoding: data.prefix(Self.most), as: UTF8.self))
        isCut = data.count > Self.most
    }

    init(_ text: String) {
        settings = Toolbox.header(text).filter { !["name", "description"].contains($0.key) && !$0.value.isEmpty }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        guard let page = try? AttributedString(markdown: Self.body(text), options: .init(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)) else { return }
        /// The table and the line list each part is in: a second paragraph has no mark.
        var block: Int?, row: Int?, marked = Set<Int>()
        for run in page.runs {
            let own = run.presentationIntent?.components ?? [], piece = Self.piece(page, run)
            guard let first = own.first else {
                // Tags alone on their line. A comment is not for people.
                let tag = String(page[run.range].characters).replacing(#/<!--(.|\n)*?-->/#, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !tag.isEmpty { parts.append(Part(id: parts.count, kind: .tag, text: AttributedString(tag))) }
                block = nil
                continue
            }
            if let table = own.first(where: { if case .table = $0.kind { true } else { false } }), own.count > 1, case .tableCell(let column) = first.kind, case .table(let columns) = table.kind {
                if block != table.identity { parts.append(Part(id: parts.count, kind: .table)); (block, row) = (table.identity, nil) }
                // An empty cell is not said.
                if row != own[1].identity { parts[parts.count - 1].rows.append(Array(repeating: AttributedString(), count: columns.count)); row = own[1].identity }
                if column < columns.count { parts[parts.count - 1].rows[parts[parts.count - 1].rows.count - 1][column] += piece }
                continue
            }
            if block == first.identity { parts[parts.count - 1].text += piece; continue }
            block = first.identity
            var part = Part(id: parts.count, text: piece)
            switch first.kind {
            case .header(let level): part.kind = .title(level)
            case .codeBlock: part.kind = .code; part.text = AttributedString(String(piece.characters).trimmingCharacters(in: .newlines))
            case .thematicBreak: part.kind = .line
            default: break
            }
            var list: PresentationIntent.IntentType?
            for one in own {
                switch one.kind {
                case .blockQuote: part.isQuote = true
                case .orderedList, .unorderedList:
                    part.depth += 1
                    if list == nil { list = one }
                default: break
                }
            }
            if let list, let item = own.first(where: { if case .listItem = $0.kind { true } else { false } }), case .listItem(let number) = item.kind, marked.insert(item.identity).inserted {
                part.mark = list.kind == .orderedList ? "\(number)." : "•"
                for (box, mark) in [("[ ] ", "☐"), ("[x] ", "☑"), ("[X] ", "☑")] where String(part.text.characters.prefix(4)) == box {
                    part.mark = mark
                    part.text.removeSubrange(part.text.startIndex..<part.text.index(part.text.startIndex, offsetByCharacters: 4))
                }
            }
            parts.append(part)
        }
    }

    /// Without the settings on top. A tag alone on its line gets a line before and after: what it holds is then read as the rest.
    private static func body(_ text: String) -> String {
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---", let end = lines.dropFirst().firstIndex(where: { $0.hasPrefix("---") }) { lines.removeSubrange(...end) }
        var isCode = false
        return lines.map { line in
            let bare = line.trimmingCharacters(in: .whitespaces)
            if bare.hasPrefix("```") || bare.hasPrefix("~~~") { isCode.toggle() }
            return !isCode && line.wholeMatch(of: #/<\/?[A-Za-z][\w\-]*>/#) != nil ? "\n\(line)\n" : line
        }.joined(separator: "\n")
    }
    /// Only a link to a site leads somewhere from here.
    private static func piece(_ page: AttributedString, _ run: AttributedString.Runs.Run) -> AttributedString {
        var piece = AttributedString(page[run.range])
        piece.presentationIntent = nil
        if let link = run.link, !["https", "http"].contains(link.scheme ?? "") { piece.link = nil }
        if run.inlinePresentationIntent?.contains(.inlineHTML) == true, String(piece.characters).wholeMatch(of: #/<\/?(b|i|u|em|strong|br|sub|sup|kbd|span|img|a|p)\b[^>]*>/#) != nil { return AttributedString() }
        return piece
    }
}

extension URL { var isMarkdown: Bool { ["md", "mdc", "markdown"].contains(pathExtension.lowercased()) } }
extension Gear {
    /// The text its tools read, when it is one for people too. Settings may hold keys: never shown.
    var page: URL? { kind != .connector && !isGone && text.isMarkdown && text.isThere ? text : nil }
}

// MARK: on screen

/// The first lines, as a small page. A click or Space opens all of it.
struct PagePicture: View {
    let url: URL
    @State private var page: Markdown?
    @State private var isOpen = false
    @State private var isHovered = false
    @State private var source = QuickLook.Source()
    @Environment(AIModel.self) private var ai
    private static let room = CGSize(width: 200, height: 150), zoom = 0.5

    var body: some View {
        ZStack {
            if let page {
                Button(action: open) {
                    PageText(page: page, most: 16).padding(26)
                        .frame(width: Self.room.width / Self.zoom, height: Self.room.height / Self.zoom, alignment: .topLeading).clipped()
                        .scaleEffect(Self.zoom).frame(width: Self.room.width, height: Self.room.height)
                        .background(Theme.raised).clipShape(.rect(cornerRadius: 6))
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.text.opacity(0.16), lineWidth: 0.5) }
                        .shadow(color: Theme.shadow.opacity(0.12), radius: 2, y: 1)
                        .overlay(alignment: .bottomTrailing) { if isHovered { ExpandHint() } }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain).onHover { isHovered = $0 }.help("Read it (Space)")
                .accessibilityElement(children: .ignore).accessibilityLabel("Read \(url.lastPathComponent)").accessibilityAddTraits(.isButton).accessibilityAction { open() }
                .transition(.opacity)
            }
        }
        // Always the same height: from one line to the next, the buttons stay in place.
        .frame(maxWidth: .infinity, minHeight: Self.room.height, maxHeight: Self.room.height)
        .animation(.easeOut(duration: 0.16), value: page == nil)
        .onAppear { source.open = open; QuickLook.shared.show(source) }
        .onDisappear { QuickLook.shared.leave(source) }
        .task { await read() }
        .sheet(isPresented: $isOpen) { if let page { PageSheet(url: url, page: page) } }
    }

    private func read() async { page = await Task.detached { [url] in Markdown(file: url) }.value }
    /// Read again: someone may have changed it since.
    private func open() { Task { await read(); if page == nil { ai.forgetMissing() } else { isOpen = true } } }
}

/// All of it, wide enough to read.
private struct PageSheet: View {
    let url: URL
    let page: Markdown
    @Environment(AIModel.self) private var ai
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                // All skills are called SKILL.md: their folder has the name.
                Text(["SKILL.md", "agent.md"].contains(url.lastPathComponent) ? url.deletingLastPathComponent().lastPathComponent : url.lastPathComponent).font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Text("\(place(of: url.path, in: ai.home)) › \(url.lastPathComponent)").font(Theme.caption).foregroundStyle(Theme.secondary).truncationMode(.middle)
            }
            .lineLimit(1).padding(.horizontal, 24).padding(.vertical, 14)
            Theme.line.frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !page.settings.isEmpty { Facts(page.settings).padding(12).background(Theme.backdrop, in: .rect(cornerRadius: 8)) }
                    PageText(page: page).textSelection(.enabled)
                    if page.isCut { Text("It goes on. Open it to read the rest.").font(Theme.caption).foregroundStyle(Theme.secondary) }
                }
                .padding(.horizontal, 40).padding(.vertical, 24).frame(maxWidth: .infinity, alignment: .leading)
            }
            Theme.line.frame(height: 1)
            HStack(spacing: 8) {
                Button("Open") { NSWorkspace.shared.open(url) }.buttonStyle(ActionButtonStyle())
                Button("Close") { dismiss() }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
            }
            .padding(14)
        }
        .frame(width: 680, height: min(860, (NSApp.mainWindow?.frame.height ?? 680) - 70))
        .foregroundStyle(Theme.text).background(Theme.background)
    }
}

/// The text itself.
struct PageText: View {
    let page: Markdown
    /// For the small page: only what fits.
    var most = Int.max

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(page.parts.prefix(most)) { part in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let mark = part.mark { Text(mark).monospacedDigit().foregroundStyle(Theme.secondary).frame(minWidth: 16, alignment: .trailing) }
                    drawn(part).frame(maxWidth: .infinity, alignment: .leading)
                }
                // Under its mark, or where it would be.
                .padding(.leading, CGFloat(max(0, part.depth - 1)) * 24 + (part.depth > 0 && part.mark == nil ? 24 : 0))
                .padding(.leading, part.isQuote ? 14 : 0)
                .overlay(alignment: .leading) { if part.isQuote { Theme.line.frame(width: 3).clipShape(.capsule) } }
                .padding(.top, part.id == 0 ? 0 : above(part))
            }
        }
        .font(.system(size: 13.5)).lineSpacing(3).tint(Theme.accent)
    }

    private func above(_ part: Markdown.Part) -> CGFloat {
        switch part.kind {
        case .title(let level): level < 3 ? 26 : 18
        case .line: 20
        default: part.depth > 0 ? 6 : 11
        }
    }
    @ViewBuilder private func drawn(_ part: Markdown.Part) -> some View {
        switch part.kind {
        case .title(let level): Text(part.text).font(.system(size: level == 1 ? 22 : level == 2 ? 17 : 14.5, weight: .semibold)).tracking(level == 1 ? -0.4 : 0).accessibilityAddTraits(.isHeader)
        case .text: Text(part.text).foregroundStyle(part.isQuote ? Theme.secondary : Theme.text)
        case .tag: Text(part.text).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.secondary)
        case .code: Text(part.text).font(.system(size: 12, design: .monospaced)).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.backdrop, in: .rect(cornerRadius: 8))
        case .line: Theme.line.frame(height: 1)
        case .table: TableView(rows: part.rows)
        }
    }
}

struct TableView: View {
    let rows: [[AttributedString]]
    var body: some View {
        let cells = rows.flatMap { $0 }, columns = rows.first?.count ?? 0
        TableLayout(columns: columns) {
            ForEach(cells.indices, id: \.self) { Text(cells[$0]).fontWeight($0 < columns ? .semibold : nil) }
            ForEach(0..<max(0, rows.count - 1), id: \.self) { _ in Theme.line }
        }
        .font(.system(size: 12.5)).padding(12).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line) }
    }
}
/// The cells, row by row, then the lines between the rows. Not a `Grid`: in a page that scrolls, a long cell was drawn over what follows.
struct TableLayout: Layout {
    let columns: Int
    static let gap = CGSize(width: 18, height: 17)

    /// A narrow column takes what it needs. The others share what is left.
    static func widths(_ ideal: [Double], in width: Double) -> [Double] {
        var widths = ideal, left = width - Double(gap.width) * Double(ideal.count - 1), wide = Set(ideal.indices)
        while let narrow = wide.first(where: { ideal[$0] <= left / Double(wide.count) }) { left -= ideal[narrow]; wide.remove(narrow) }
        for column in wide { widths[column] = max(0, left / Double(wide.count)) }
        return widths
    }
    private func measure(_ subviews: Subviews, _ width: CGFloat?) -> (widths: [Double], heights: [Double]) {
        guard columns > 0 else { return ([], []) }
        let lines = (subviews.count + 1) / (columns + 1), cells = subviews.prefix(lines * columns)
        var ideal = Array(repeating: 0.0, count: columns)
        for (index, cell) in cells.enumerated() { ideal[index % columns] = max(ideal[index % columns], Double(cell.sizeThatFits(.unspecified).width.rounded(.up))) }
        let widths = width.map { Self.widths(ideal, in: Double($0)) } ?? ideal
        var heights = Array(repeating: 0.0, count: lines)
        for (index, cell) in cells.enumerated() { heights[index / columns] = max(heights[index / columns], Double(cell.sizeThatFits(ProposedViewSize(width: widths[index % columns], height: nil)).height)) }
        return (widths, heights)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (widths, heights) = measure(subviews, proposal.width)
        return CGSize(width: widths.reduce(0, +) + Double(max(0, widths.count - 1)) * Double(Self.gap.width), height: heights.reduce(0, +) + Double(max(0, heights.count - 1)) * Double(Self.gap.height))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (widths, heights) = measure(subviews, bounds.width)
        var y = Double(bounds.minY)
        for row in heights.indices {
            var x = Double(bounds.minX)
            for column in 0..<columns {
                subviews[row * columns + column].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: widths[column], height: heights[row]))
                x += widths[column] + Double(Self.gap.width)
            }
            y += heights[row] + Double(Self.gap.height)
            if row < heights.count - 1 { subviews[heights.count * columns + row].place(at: CGPoint(x: Double(bounds.minX), y: y - Double(Self.gap.height) / 2 - 0.5), proposal: ProposedViewSize(width: bounds.width, height: 1)) }
        }
    }
}
