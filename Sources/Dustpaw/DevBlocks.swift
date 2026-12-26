import Foundation

/// The blocks of the AI and dev page: what things are, or who put them there.
enum DevBlocks {
    enum Lens: String, CaseIterable, Sendable { case family = "Type", owner = "Added by" }
    static let words = BlockWords(names: [.unused: "No longer used", .inUse: "Still in use", .unknown: "Can’t tell"], labels: [.unused: ["no longer used", "unused"], .inUse: ["in use"], .unknown: ["can’t tell"]])

    /// The first word of a block that opens on a list says which list.
    enum Opens: String { case copies, finished, builds, temporary, projects, tools, languages, talks, gear }
    static func opens(_ block: Block) -> Opens? { block.id.split(separator: " ").first.flatMap { Opens(rawValue: String($0)) } }

    enum Family: String, CaseIterable {
        case projects = "Projects", tools = "Command line", languages = "Languages", talks = "Conversations", gear = "Skills and connectors"
        var icon: Icon { switch self { case .projects: .folderGit; case .tools: .terminalMenu; case .languages: .code; case .talks: .messages; case .gear: .plug } }
        var noun: String { switch self { case .projects, .gear: "item"; case .tools: "tool"; case .languages: "version"; case .talks: "conversation" } }
        var about: String {
            switch self {
            case .projects: "Your code, and all that tools and AI made around it."
            case .tools: "Programs you start by typing their name in Terminal. AI tools start them too."
            case .languages: "What programs are written in. Each project may count on a version of its own."
            case .talks: "What you and your AI tools wrote to each other."
            case .gear: "What you added to your AI tools: know-how, helpers and links to other apps."
            }
        }
        /// By owner, one block for all of them.
        var whole: Group? { switch self { case .projects: nil; case .tools: Group(.tools, "", rawValue, noun, icon, about); case .languages: Group(.languages, "", rawValue, noun, icon, about); case .talks: Group(.talks, "", rawValue, noun, icon, about); case .gear: Group(.gear, "", rawValue, noun, icon, about) } }
    }
    struct Group: Hashable {
        let id: String, name: String, noun: String, icon: Icon, about: String
        init(_ opens: Opens, _ part: String, _ name: String, _ noun: String, _ icon: Icon, _ about: String) { (id, self.name, self.noun, self.icon, self.about) = (part.isEmpty ? opens.rawValue : "\(opens.rawValue) \(part)", name, noun, icon, about) }
    }
    struct Thing {
        let id: String, bytes: Int, state: Block.State, owner: Owner, family: Family, group: Group
        /// A copy goes with the others of its project, a finished project alone.
        var leaf: (id: String, name: String, about: String)?
        /// Who made it, or who uses it.
        var marks: Set<Owner> = []
        /// The day it arrived. Nil when nothing says it.
        var added: Date?
        /// A newer version is out.
        var isLate = false
        var name = ""
    }

    static func things(_ leftovers: [Leftover], _ programs: [Program], _ talks: [Conversation], _ gear: [Gear], sizes: [String: Int], owners: [String: Owner], newest: [String: Newest] = [:]) -> [Thing] {
        let sites = Set(leftovers.filter { $0.kind == .project && $0.state == .unused }.map(\.site)), site = sites.count == 1 ? sites.first! : nil
        return leftovers.map { one in
            let (group, leaf): (Group, (String, String, String)?) = switch one.kind {
            case .copy: (Group(.copies, "", "Copies made by AI", "copy", .copy, "An AI tool often works in a copy of a project, and leaves it there once it is done."), (one.name, one.name, "Copies of \(one.name)."))
            case .project where one.state == .unused: (Group(.finished, "", "Finished" + (site.map { ", on \($0)" } ?? ""), "project", .history, "All their work is in the main branch, and nothing changed in 6 months."), (one.path, one.name, "All its work is in the main branch, and nothing changed in 6 months."))
            case .project where one.state == .unknown: (Group(.projects, "unsure", "May exist only here", "project", .folder, "Nothing proves that their work is saved anywhere else."), nil)
            case .project: (Group(.projects, "", "You work on these", "project", .folderGit, "Changed in the last 6 months, open in an app, or not finished yet."), nil)
            case .build: (Group(.builds, "", "Build files", "folder", .box, "Packages and compiled code. Your tools make them again when they need them."), nil)
            case .temporary: (Group(.temporary, "", "Temporary folders", "folder", .clock, "Where an AI tool puts its drafts during a conversation."), nil)
            }
            return Thing(id: one.id, bytes: one.bytes, state: one.state, owner: one.owner, family: .projects, group: group, leaf: leaf, marks: [one.owner], added: one.added, name: one.kind == .copy ? "\(one.name) › \((one.path as NSString).lastPathComponent)" : one.name)
        } + programs.map { one in
            let owner = owners[one.id] ?? .unknown
            return Thing(id: one.id, bytes: sizes[one.id] ?? 0, state: one.state(), owner: owner, family: one.language == nil ? .tools : .languages,
                         group: one.language.map { Group(.languages, $0.rawValue, $0.rawValue, "version", .code, $0.about) } ?? Group(.tools, one.filter, one.filter, "tool", .terminalMenu, one.filterAbout), marks: [owner], added: one.installed, isLate: one.newer(newest) != nil, name: one.title)
        } + talks.map { one in
            // Personal: never called unused.
            Thing(id: one.id, bytes: one.bytes, state: .inUse, owner: .tool(one.tool), family: .talks, group: Group(.talks, one.tool.rawValue, one.tool.rawValue, "conversation", .messages, "What you and \(one.tool.rawValue) wrote to each other."), marks: [.tool(one.tool)], added: one.started, name: one.title)
        } + gear.map { one in
            Thing(id: one.id, bytes: one.bytes ?? 0, state: one.state(among: gear), owner: Owner(one), family: .gear, group: Group(.gear, one.kind.filter, one.kind.filter, String(one.kind.filter.lowercased().dropLast()), one.kind.icon, one.kind.about), marks: Set(one.tools.map(Owner.tool)), isLate: one.newer(newest) != nil)
        }
    }

    /// `coming` are the types that are still being read.
    static func tree(_ things: [Thing], _ lens: Lens, coming: Set<Family> = []) -> Block {
        var parts: [Block] = switch lens {
        case .family: Family.allCases.map { family in
            let own = things.filter { $0.family == family }
            var block = Block(id: family.rawValue, name: family.rawValue, icon: family.icon, noun: family.noun, line: line(family, own), parts: groups(own) { $0.group })
            (block.about, block.isComing) = (family.about, coming.contains(family))
            return block
        }
        case .owner: Dictionary(grouping: things, by: \.owner).map { owner, own in
            let parts = groups(own) { $0.family.whole ?? $0.group }
            var block = Block(id: owner.name, name: owner.name, noun: "item", line: parts.sorted { $0.count > $1.count }.prefix(2).map { whole($0.count, $0.noun) }.joined(separator: ", ") + ".", parts: parts)
            (block.owner, block.marks) = (owner, [])
            block.about = switch owner { case .tool(let tool): "What \(tool.rawValue) made, installed or keeps on this Mac."; case .you: "Projects with commits of yours."; case .unknown: "Nothing proves that an AI tool put these here." }
            return block
        }.sorted { ($0.owner == .unknown ? 0 : 1, $0.bytes, $1.name) > ($1.owner == .unknown ? 0 : 1, $1.bytes, $0.name) }
        }
        // Nobody knows whose the rest is.
        if lens == .owner, !coming.isEmpty { var rest = Block(id: "coming", name: "On its way", things: []); rest.isComing = true; parts.append(rest) }
        return Block(id: "dev", name: "AI and dev", noun: "item", parts: parts)
    }
    /// "12 projects, 15 AI copies."
    private static func line(_ family: Family, _ things: [Thing]) -> String {
        guard family == .projects else { return family == .tools || family == .languages ? "\(count(things.count, family.noun))." : "\(things.count.formatted(.number.locale(english))) of them." }
        func number(_ ids: String...) -> Int { things.count { ids.contains($0.group.id) } }
        let words = [(number("projects", "projects unsure", "finished"), "project"), (number("copies"), "AI copy"), (number("temporary"), "temporary folder"), (number("builds"), "build folder")].filter { $0.0 > 0 }.prefix(2)
        return words.map { whole($0.0, $0.1) }.joined(separator: ", ") + "."
    }
    /// A number stays with its word.
    private static func whole(_ n: Int, _ noun: String) -> String { count(n, noun).replacing(" ", with: "\u{00A0}") }
    private static func groups(_ things: [Thing], by group: (Thing) -> Group) -> [Block] {
        func list(_ id: String, _ name: String, _ icon: Icon, _ noun: String, _ about: String, _ own: [Thing]) -> Block {
            var block = Block(id: id, name: name, icon: icon, noun: noun, things: own.map { ($0.id, $0.bytes, $0.state) })
            block.marks = own.reduce(into: []) { $0.formUnion($1.marks) }
            block.updates = own.count(where: \.isLate)
            block.about = about
            // Its logo says it already.
            if let tool = own[0].family == .talks && block.marks.count == 1 ? block.marks.first : nil, block.name == tool.name { (block.owner, block.marks) = (tool, []) }
            return block
        }
        return Dictionary(grouping: things, by: group).map { group, own in
            guard own[0].leaf != nil else { return list(group.id, group.name, group.icon, group.noun, group.about, own) }
            var block = Block(id: group.id, name: group.name, icon: group.icon, noun: group.noun, parts: Dictionary(grouping: own) { $0.leaf!.id }.map { list("\(group.id) \($0)", $1[0].leaf!.name, .folderGit, group.noun, $1[0].leaf!.about, $1) }.sorted(by: isBefore))
            block.about = group.about
            return block
        }.sorted(by: isBefore)
    }
    private static func isBefore(_ a: Block, _ b: Block) -> Bool { (a.bytes, b.name) > (b.bytes, a.name) }
}

extension Program {
    /// Something that needs it, or runs it, keeps it.
    func state(now: Date = .now) -> Block.State { !neededBy.isEmpty ? .inUse : signal(now: now) != nil ? .unused : use == .unknown ? .unknown : .inUse }
}
extension Gear {
    func state(among all: [Gear], now: Date = .now) -> Block.State {
        switch signal(among: all, now: now) {
        case .unused, .folderGone, .programGone: .unused
        // The tools read instructions each time. Not all of them say when they last used the rest.
        default: used != nil || kind == .instructions || origin == .tool ? .inUse : .unknown
        }
    }
}
