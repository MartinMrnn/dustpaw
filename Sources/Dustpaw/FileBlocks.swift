import Foundation

/// Files and apps in blocks: what things are, then where they come from, then the things themselves. Each place has its own, and each day of the Calendar.
enum FileBlocks {
    static let words = BlockWords(names: [.unused: "Not opened for 6 months", .inUse: "Still in use", .unknown: "Can’t tell"], labels: [.unused: ["not opened for 6 months", "not opened"], .inUse: ["in use"], .unknown: ["can’t tell"]])

    static func tree(_ items: [FileItem], apps: [AppItem], home: URL, now: Date = .now, name: String = "Files") -> Block {
        typealias Thing = (id: String, bytes: Int, state: Block.State)
        let limit = limit(now), root = home.path
        func source(_ item: FileItem) -> Source {
            switch item.origin {
            case .screen: return Source(id: "screen", name: item.kind == .videos ? "Screen recordings" : "Screenshots", icon: item.kind == .videos ? .video : .photo)
            case .site(let name): return Source(id: "site \(name)", name: name, icon: .globe)
            case .camera(let name): return Source(id: "camera \(name)", name: name, icon: item.kind == .videos ? .video : .photo)
            case nil: break
            }
            let folders = item.path.dropFirst(root.count).split(separator: "/").dropLast()
            let folder = (item.isHidden ? folders.first { $0.hasPrefix(".") } : nil) ?? folders.first
            return folder.map { Source(id: "folder \($0)", name: String($0), icon: .folder) } ?? Source(id: "home", name: "Home folder", icon: .folder)
        }

        var things: [Kind: [Source: [Thing]]] = [:]
        for item in items {
            things[Kind(item), default: [:]][source(item), default: []].append((item.path, item.size, item.state(limit)))
        }
        var blocks = Kind.allCases.map { kind in
            let parts = (things[kind] ?? [:]).map { personal(Block(id: $0.key.id, name: $0.key.name, icon: $0.key.icon, noun: kind.noun, things: $0.value)) }
            return personal(Block(id: kind.rawValue, name: kind.rawValue, icon: kind.icon, noun: kind.noun, line: kind == .hidden ? "Put there by your apps and tools." : nil, parts: sorted(parts)))
        }
        blocks.append(personal(Block(id: Self.apps, name: Self.apps, icon: .appWindow, noun: "app", things: apps.map { app in
            (app.path, app.size, app.state(limit))
        })))
        // What the person cannot see in the Finder comes last.
        let hidden = blocks.firstIndex { $0.id == Kind.hidden.rawValue }.map { blocks.remove(at: $0) }
        return Block(id: "files", name: name, parts: sorted(blocks) + [hidden].compactMap { $0 })
    }
    /// Before anything is read: the types of the last time, or any that may come.
    static func coming(_ last: [String] = []) -> Block {
        let last = last.compactMap(Kind.init(rawValue:))
        return Block(id: "files", name: "Files", parts: (last.isEmpty ? Kind.allCases : last).map { var one = Block(id: $0.rawValue, name: $0.rawValue, icon: $0.icon, things: []); one.isComing = true; return one })
    }
    /// What is there more than once, by type. One of each stays: only the others are weighed.
    static func twice(_ copies: [[FileItem]]) -> Block {
        Block(id: "copies", name: "Duplicates", parts: sorted(Dictionary(grouping: copies) { Kind($0[0]) }.map { kind, groups in
            Block(id: kind.rawValue, name: kind.rawValue, icon: kind.icon, noun: kind.noun, things: groups.map { ($0[0].group, $0[0].size * ($0.count - 1), .unused) })
        }))
    }
    static let twiceWords = BlockWords(names: [.unused: "Extra copies"], labels: [.unused: ["of extra copies", "extra"]])
    static let apps = "Apps"
    /// Before that day, it is old. As for a project nobody touches.
    static func limit(_ now: Date = .now) -> Date { Calendar.current.date(byAdding: .month, value: -6, to: now)! }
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
