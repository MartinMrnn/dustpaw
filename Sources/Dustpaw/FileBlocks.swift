import Foundation

/// The blocks of the Files page: what things are, then where they come from, then the things themselves.
enum FileBlocks {
    /// What is in blue. The two questions are asked of the same blocks.
    enum Lens: String, CaseIterable, Sendable {
        case year = "Not opened for a year", twice = "Twice"
        var words: BlockWords {
            switch self {
            case .year: BlockWords(names: [.unused: rawValue, .inUse: "Still in use", .unknown: "Can’t tell"], labels: [.unused: ["not opened for a year", "not opened"], .inUse: ["in use"], .unknown: ["can’t tell"]])
            case .twice: BlockWords(names: [.unused: "Extra copy", .inUse: "Only copy"], labels: [.unused: ["of extra copies", "extra"], .inUse: ["only here once", "once"]])
            }
        }
    }

    /// `twice` holds the extra copies, and is nil for the other question.
    static func tree(_ items: [FileItem], projects: Set<String> = [], apps: [AppItem], twice: Set<String>? = nil, home: URL, now: Date = .now) -> Block {
        typealias Thing = (id: String, bytes: Int, state: Block.State)
        let limit = limit(now), root = home.path
        /// Whether a folder is in a project. A folder is asked about once.
        var known: [Substring: Bool] = [:]
        func isInProject(_ path: Substring) -> Bool {
            guard path.count > root.count, let slash = path.lastIndex(of: "/") else { return false }
            if let answer = known[path] { return answer }
            let answer = projects.contains(String(path)) || isInProject(path[..<slash])
            known[path] = answer
            return answer
        }
        func source(_ item: FileItem) -> Source {
            switch item.origin {
            case .screen: return Source(id: "screen", name: item.kind == .videos ? "Screen recordings" : "Screenshots", icon: item.kind == .videos ? .video : .photo)
            case .site(let name): return Source(id: "site \(name)", name: name, icon: .globe)
            case .camera(let name): return Source(id: "camera \(name)", name: name, icon: item.kind == .videos ? .video : .photo)
            case nil: break
            }
            if !projects.isEmpty, isInProject(Substring(item.path)) { return Source(id: "projects", name: "Your projects", icon: .folderGit) }
            let folders = item.path.dropFirst(root.count).split(separator: "/").dropLast()
            let folder = (item.isHidden ? folders.first { $0.hasPrefix(".") } : nil) ?? folders.first
            return folder.map { Source(id: "folder \($0)", name: String($0), icon: .folder) } ?? Source(id: "home", name: "Home folder", icon: .folder)
        }

        var things: [Kind: [Source: [Thing]]] = [:]
        for item in items {
            let state: Block.State = twice.map { $0.contains(item.path) ? .unused : .inUse } ?? item.state(limit)
            things[Kind(item), default: [:]][source(item), default: []].append((item.path, item.size, state))
        }
        var blocks = Kind.allCases.map { kind in
            let parts = (things[kind] ?? [:]).map { personal(Block(id: $0.key.id, name: $0.key.name, icon: $0.key.icon, noun: kind.noun, things: $0.value)) }
            return personal(Block(id: kind.rawValue, name: kind.rawValue, icon: kind.icon, noun: kind.noun, line: kind == .hidden ? "Put there by your apps and tools." : nil, parts: sorted(parts)))
        }
        blocks.append(personal(Block(id: Self.apps, name: Self.apps, icon: .appWindow, noun: "app", things: apps.map { app in
            (app.path, app.size, twice == nil ? app.state(limit) : .inUse)
        })))
        // What the person cannot see in the Finder comes last.
        let hidden = blocks.firstIndex { $0.id == Kind.hidden.rawValue }.map { blocks.remove(at: $0) }
        return Block(id: "files", name: "Files", parts: sorted(blocks) + [hidden].compactMap { $0 })
    }
    static let apps = "Apps"
    static func limit(_ now: Date = .now) -> Date { Calendar.current.date(byAdding: .year, value: -1, to: now)! }
    private static func personal(_ block: Block) -> Block { var one = block; one.isPersonal = true; return one }
    private static func sorted(_ blocks: [Block]) -> [Block] { blocks.sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) } }

    private struct Source: Hashable { let id: String; let name: String; let icon: Icon }
    private enum Kind: String, CaseIterable {
        case videos = "Videos", documents = "Documents", photos = "Photos", music = "Music", hidden = "Hidden files"
        init(_ item: FileItem) {
            guard !item.isHidden else { self = .hidden; return }
            switch item.kind { case .videos: self = .videos; case .photos: self = .photos; case .music: self = .music; case .documents, .developer: self = .documents }
        }
        var noun: String { switch self { case .videos: "video"; case .photos: "picture"; case .music: "song"; case .documents, .hidden: "file" } }
        var icon: Icon { switch self { case .videos: .video; case .photos: .photo; case .music: .music; case .documents: .document; case .hidden: .folder } }
    }
}

extension FileItem {
    /// An app put the hidden ones there: only the app knows.
    func state(_ limit: Date) -> Block.State { isHidden ? .unknown : used < limit ? .unused : .inUse }
}
extension AppItem {
    /// Without a date, nothing says that an old app is not used.
    func state(_ limit: Date) -> Block.State { max(opened ?? changed, changed) >= limit ? .inUse : opened == nil ? .unknown : .unused }
}
