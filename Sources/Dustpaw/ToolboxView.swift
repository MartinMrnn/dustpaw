import CoreImage.CIFilterBuiltins
import SwiftUI

/// What was made for the AI tools, and which of them use it.
struct GearList: View {
    let block: Block
    let state: Block.State?
    @Environment(AIModel.self) private var ai
    @Environment(Trash.self) private var trash
    @Environment(Installers.self) private var installers

    var body: some View {
        BrowseView(listing, filter: state.flatMap { DevBlocks.words.names[$0] }, remove: remove) { entry in
            if let gear = ai.gear?.first(where: { $0.id == entry.id }) { GearDetails(gear: gear, all: ai.gear ?? [], remove: entry.canLeave ? { remove(entry) } : nil, update: { installers.update([], [gear]) }) }
        }
    }

    private func remove(_ entry: Entry) {
        guard let gear = ai.gear?.first(where: { $0.id == entry.id }) else { return }
        if gear.items.isEmpty { installers.remove(gear) } else { trash.move(gear.name, gear.items) }
    }

    private var listing: Listing {
        let wanted = Set(block.things), all = ai.gear ?? []
        // The lines without a date keep this order.
        let own = Gear.Kind.allCases.flatMap { kind in all.filter { $0.kind == kind && wanted.contains($0.id) }.sorted { ($0.name, $0.id) < ($1.name, $1.id) } }
        return Listing(value: "Last used", sort: .value, filters: block.filters + late(block), things: "", notice: notice, empty: .init(icon: .plug, title: "Nothing left here"), entries: own.map { entry($0, among: all) })
    }
    private func entry(_ one: Gear, among all: [Gear]) -> Entry {
        let detail = [one.project, one.origin == .tool ? one.holds : one.kind.rawValue].compactMap { $0 }.joined(separator: " · ")
        let removal = one.removal(ai.starter)
        return Entry(id: one.id, name: one.name, detail: detail, value: one.used.map { shortDay($0) } ?? "–", order: one.used?.timeIntervalSince1970 ?? -.infinity,
                     size: one.bytes.map(Double.init), filters: Optional(one.state(among: all)).filters.union(one.newer(ai.newest) == nil ? [] : [updateFilter]), file: one.page?.path, tools: one.tools, isFlagged: one.signal(among: all) != nil && one.state(among: all) != .unused, canLeave: removal.isOurs, leaving: removal.title)
    }
    private var notice: Listing.Notice? {
        if let refused = Listing.Notice(refused: ai.refused, home: ai.home) { return refused }
        return ai.unclear.isEmpty ? nil : .init(text: "Dustpaw can’t read \(ai.unclear.map { trail($0, in: ai.home) }.formatted(.list(type: .and).locale(english))).")
    }
}

private struct GearDetails: View {
    let gear: Gear
    let all: [Gear]
    let remove: (() -> Void)?
    let update: () -> Void
    @Environment(AIModel.self) private var ai

    var body: some View {
        if let about = gear.about, !about.isEmpty { Text(Conversation.excerpt(about)).font(Theme.caption).foregroundStyle(Theme.secondary).textSelection(.enabled) }
        if let words = gear.signal(among: all)?.words(for: gear, among: all, home: ai.home) { Caution(title: words.title, text: words.text) }
        Facts(gear.facts(home: ai.home) + (news.map { [("Updates", $0)] } ?? []))
        if gear.newer(ai.newest) != nil, case .run = Way(gear.upgrade, of: gear.file, ai.starter) { Button("Update…", action: update).buttonStyle(ActionButtonStyle(kind: .primary)) }
        if gear.kind == .connector, gear.origin == .account { Text("This Mac may miss some: the full list is on claude.ai.").font(Theme.caption).foregroundStyle(Theme.secondary) }
        let removal = gear.removal(ai.starter)
        if !removal.isOurs, let place = gear.manager { HowToDelete(where: place) }
        // Settings hold keys: they are shown in the Finder, never opened from here. The connectors of an account have no file.
        if gear.kind != .connector || gear.origin != .account { FileButtons(url: gear.file, openTitle: remove == nil || gear.isGone ? nil : "Open", open: { _ in NSWorkspace.shared.open(gear.text) }, missing: { ai.forgetMissing() }, remove: remove, removeTitle: removal.title) }
    }
}

private extension GearDetails {
    /// A connector is online, or it is as recent as the tool that runs it.
    var news: String? {
        switch gear.start {
        case .online: return "Always up to date: it is online"
        case .here(let program?): return ai.programs?.first { $0.commands.contains(program) }.flatMap { updateWords($0, ai.newest) }
        default: break
        }
        guard let words = updateWords(gear, ai.newest) else { return nil }
        guard gear.kind == .skill else { return words }
        return ai.newest[gear.key]?.version == nil ? "Made here, no version" : gear.newer(ai.newest) == nil ? words : "Its Git repository has something new"
    }
}

/// Why a line has its orange dot.
struct Caution: View {
    let title: String, text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) { Text(title).font(.system(size: 12, weight: .semibold)); Text(text).font(Theme.caption) }
            .foregroundStyle(Mood.Level.warning.ink).padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.caution, in: .rect(cornerRadius: 8))
            .accessibilityElement(children: .combine)
    }
}

/// Who uses a line, their logos a little tilted.
struct ToolLogos: View {
    let tools: [Tool]
    var body: some View {
        HStack(spacing: -20) { ForEach(tools, id: \.self) { Image(nsImage: $0.logo) } }
            // The room of the shadows sticks out: the logos line up with the columns.
            .padding(.horizontal, -4)
            .help(tools.map(\.rawValue).formatted(.list(type: .and).locale(english)))
            .accessibilityHidden(true)
    }
}

/// Who put something there, small and flat.
struct OwnerMark: View {
    let owner: Owner
    let size: Double
    var body: some View {
        Group {
            if case .tool(let tool) = owner { Image(nsImage: tool.flat).resizable().interpolation(.high) }
            else { IconView(owner == .you ? .person : .dots, size: size * 0.6).foregroundStyle(owner == .you ? Theme.accent : Theme.secondary).frame(width: size, height: size).background(owner == .you ? Theme.selection : Theme.track, in: .rect(cornerRadius: size * 0.28)) }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}
struct OwnerMarks: View {
    let marks: Set<Owner>
    let size: Double
    var body: some View {
        // Without a proof, there is nobody to show.
        let known = (Tool.allCases.map(Owner.tool) + [.you]).filter(marks.contains)
        if !known.isEmpty { HStack(spacing: 5) { ForEach(known, id: \.self) { OwnerMark(owner: $0, size: size) } } }
    }
}

extension Tool {
    @MainActor private static var logos: [Tool: NSImage] = [:]

    /// The icon of its app, or a terminal without it.
    @MainActor var flat: NSImage {
        Logo.of([app.id]) ?? NSImage(size: CGSize(width: 32, height: 32), flipped: false) { frame in
            NSColor.white.setFill()
            NSBezierPath(roundedRect: frame.insetBy(dx: 3, dy: 3), xRadius: 6, yRadius: 6).fill()
            Icon.terminal.image.draw(in: frame.insetBy(dx: 8, dy: 8))
            return true
        }
    }

    /// The icon of its app, tilted, with the shadows of the sheets of Clean. Drawn once: a long list scrolls without working them out.
    @MainActor var logo: NSImage {
        if let logo = Self.logos[self] { return logo }
        let tilted = Self.tilted(flat)
        let logo = NSImage(size: CGSize(width: 40, height: 40), flipped: false) { frame in
            for (blur, drop, strength) in [(4.0, -1.5, 0.14), (1.0, 0.0, 0.45)] {
                let shadow = NSShadow()
                shadow.shadowBlurRadius = blur; shadow.shadowOffset = CGSize(width: 0, height: drop); shadow.shadowColor = NSColor(Theme.shadow.opacity(strength))
                shadow.set()
                tilted.draw(in: frame)
            }
            return true
        }
        Self.logos[self] = logo
        return logo
    }

    /// Turned by 5°, then by 26° around its upright axis, seen from five times its width. In the middle of 40 points for 32.
    @MainActor private static func tilted(_ flat: NSImage) -> NSImage {
        var frame = CGRect(x: 0, y: 0, width: 128, height: 128)
        let tilt = CIFilter.perspectiveTransform()
        guard let picture = flat.cgImage(forProposedRect: &frame, context: nil, hints: nil) else { return flat }
        let side = Double(picture.width), turn = 5 * Double.pi / 180, depth = 26 * Double.pi / 180
        func corner(_ x: Double, _ y: Double) -> CGPoint {
            let across = x * cos(turn) - y * sin(turn), up = x * sin(turn) + y * cos(turn), near = 5 / (5 - across * sin(depth))
            return CGPoint(x: (across * cos(depth) * near + 0.625) * side, y: (up * near + 0.625) * side)
        }
        tilt.inputImage = CIImage(cgImage: picture)
        (tilt.topLeft, tilt.topRight, tilt.bottomRight, tilt.bottomLeft) = (corner(-0.5, 0.5), corner(0.5, 0.5), corner(0.5, -0.5), corner(-0.5, -0.5))
        guard let image = tilt.outputImage, let drawn = CIContext().createCGImage(image, from: CGRect(x: 0, y: 0, width: side * 1.25, height: side * 1.25)) else { return flat }
        return NSImage(cgImage: drawn, size: CGSize(width: 40, height: 40))
    }
}

// MARK: words

/// ".codex › config.toml", starting from the home folder.
private func trail(_ file: URL, in home: URL) -> String {
    let folder = place(of: file.path, in: home)
    return folder == "Home folder" ? file.lastPathComponent : "\(folder) › \(file.lastPathComponent)"
}

extension Gear.Kind {
    var icon: Icon { switch self { case .skill, .plugin: .toolbox; case .connector: .plug; case .agent: .person; case .instructions: .document } }
    var filter: String {
        switch self {
        case .skill, .plugin: "Skills"
        case .connector: "Connectors"
        case .agent: "Agents"
        case .instructions: "Instructions"
        }
    }
    var about: String {
        switch self {
        case .skill, .plugin: "What teaches an AI tool to do something, alone or in a plugin."
        case .connector: "Links between an AI tool and other apps, such as a calendar."
        case .agent: "Helpers that an AI tool gives a part of its work to."
        case .instructions: "Your rules, such as CLAUDE.md. An AI tool reads them each time it starts."
        }
    }
}

extension Gear {
    /// Where to delete what does not go to the Trash.
    var manager: String? {
        let names = readers.map(\.name).formatted(.list(type: .or).locale(english))
        switch (kind, origin) {
        case (_, .tool): return nil
        case (.plugin, .account): return "the Claude app"
        case (_, .account): return "claude.ai"
        case (.plugin, _), (_, .plugin): return readers.contains(where: \.isApp) ? "the Claude app" : tools == [.claude] ? "/plugin in Claude Code" : names
        case (.connector, _): return "the settings of \(names)"
        default: return nil
        }
    }

    func facts(home: URL) -> [(name: String, value: String)] {
        var facts = [("Works in", readers.map { $0.isOff ? "\($0.name), turned off" : $0.name }.joined(separator: "\n"))]
        let source: String? = switch origin {
        case .account: "Your Claude account"
        case .plugin(let name): "The \(name) plugin"
        case .appExtension: "An extension of the Claude app"
        case .tool, nil: nil
        }
        if kind == .connector {
            let runs = switch start {
            case .online(let site): site.map { "Online, at \($0)" } ?? "Online"
            case .here(let program): program.map { "On this Mac, with \($0)" } ?? "On this Mac"
            case nil: "Unknown"
            }
            facts += [("Kind", "MCP server"), ("Runs", runs)]
            if secrets > 0 { facts.append(("Private", "\(count(secrets, "value")), hidden here")) }
            facts.append(source.map { ("Comes from", $0) } ?? ("Set in", settings.map { trail($0, in: home) }.joined(separator: "\n")))
            return facts + (origin == .account || seen != nil ? [("Last seen", seen.map(date) ?? "Unknown")] : [])
        }
        if let source { facts.append(("Comes from", source)) }
        if let seen { facts.append(("Last seen", date(seen))) }
        if let holds, !holds.isEmpty { facts.append(("Holds", holds)) }
        if kind == .instructions { facts.append(("For", project ?? "Every project")) }
        if (kind == .skill || kind == .plugin) && origin != .tool {
            facts.append(("Used", !tools.contains(.claude) ? "Only Claude Code counts it" : uses.map { "\(count($0, "time")) by Claude Code" } ?? "Not counted yet"))
        }
        if let words, words > 0 { facts.append(("Each chat", "\(kind == .instructions ? "All of it" : kind == .plugin ? "Its descriptions" : "Its description"), \(count(words, "word"))")) }
        // An account’s folder is named with identifiers.
        return origin == .account ? facts : facts + [("Where", place(of: file.path, in: home))]
    }
}

extension Gear.Signal {
    func words(for gear: Gear, among all: [Gear], home: URL) -> (title: String, text: String) {
        func names(_ tools: [Tool]) -> String { tools.map(\.rawValue).formatted(.list(type: .and).locale(english)) }
        switch self {
        case .twoVersions(let id):
            guard let other = all.first(where: { $0.id == id }) else { return ("Two versions", "The two are not the same.") }
            let only = other.tools.filter { !gear.tools.contains($0) }, who = only.isEmpty ? other.tools : only
            return ("Two versions", "\(names(who)) \(who.count == 1 ? "reads" : "read") another “\(gear.name)”, in \(place(of: other.file.path, in: home)). The two are not the same.")
        case .unused(let day):
            return ("Not used since \(month(day))", "Claude Code still reads its \(gear.kind == .plugin ? "descriptions" : "description") at the start of every conversation.")
        case .folderGone:
            let target = (try? FileManager.default.destinationOfSymbolicLink(atPath: gear.file.path)).map { URL(fileURLWithPath: $0, relativeTo: gear.file.deletingLastPathComponent()).resolvingSymlinksInPath() }
            let what = gear.kind == .skill ? "folder" : "file"
            return ("Its \(what) is gone", target.map { "This is a link to “\($0.lastPathComponent)” in \(place(of: $0.path, in: home)), which no longer exists." } ?? "This is a link to a \(what) that no longer exists.")
        case .programGone:
            guard case .here(let program?) = gear.start else { return ("Its program is gone", "\(names(gear.tools)) can’t use this connector.") }
            return ("Its program is gone", "“\(program)” is no longer on this Mac, so \(names(gear.tools)) can’t use this connector.")
        case .tooLong(let lines): return (count(lines, "line"), "Claude Code advises fewer than 200: the longer it is, the less closely it is followed.")
        case .tooBig(let length): return (bytes(Double(length)), "Codex stops reading after the first 32 kB.")
        }
    }
}
