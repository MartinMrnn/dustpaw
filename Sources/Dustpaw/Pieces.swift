import Foundation

/// One thing that arrived on this Mac, with all it holds: a project, what an app keeps, a temporary folder, a film.
struct Piece: Identifiable, Equatable, Codable, Sendable {
    /// `tool` is a hidden folder of the home folder. `build` is what a tool makes again from a project.
    enum Kind: String, Codable, Sendable { case file, project, build, tool, appData, cache, developer, temporary }

    let path: String
    let kind: Kind
    /// Files only.
    var sort: FileKind?
    /// Without the pieces found inside: each byte is counted once.
    var bytes: Int
    /// The day it arrived here, whatever the date its author gave it.
    var added = Date.distantPast
    /// The last time something changed in it.
    var changed: Date
    /// The piece it was found in.
    var inside: String?
    /// A Git repo, wherever it is: something in it may exist nowhere else.
    var hasGit = false
    var id: String { path }
}

/// Cuts folders into pieces while they are read, one entry after the other.
struct Cutter {
    private struct Folder {
        let path: String, kind: Piece.Kind?, sort: FileKind?
        /// How many pieces were known when it was opened: the next ones are inside.
        let first: Int
        var bytes = 0, changed = Date.distantPast, isProject = false, isBuild = false
        /// Big enough to be pieces, unless this folder turns out to be one.
        var files: [Piece] = []
    }
    /// What a tool makes again, and the file that proves it, next to it.
    private static let builds = [
        "node_modules": ["package.json"], ".next": ["package.json"], ".nuxt": ["package.json"], ".turbo": ["package.json"], "dist": ["package.json"],
        ".build": ["Package.swift"], "target": ["Cargo.toml", "pom.xml"], "Pods": ["Podfile"], ".gradle": ["build.gradle", "build.gradle.kts"],
        "build": ["build.gradle", "build.gradle.kts", "CMakeLists.txt", "pubspec.yaml", "package.json"],
    ]
    static func isBuild(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent, parent = (path as NSString).deletingLastPathComponent
        return builds[name]?.contains { access("\(parent)/\($0)", F_OK) == 0 } == true || [".venv", "venv"].contains(name) && access(path + "/pyvenv.cfg", F_OK) == 0 || access(path + "/CACHEDIR.TAG", F_OK) == 0
    }
    private var open: [Folder] = []
    /// Nothing in there is a piece of its own.
    private var closed: Int?
    private(set) var pieces: [Piece] = []

    /// `kind` is set when the place alone says what it is.
    mutating func enter(_ path: String, as kind: Piece.Kind? = nil, sort: FileKind? = nil) {
        let name = (path as NSString).lastPathComponent
        var folder = Folder(path: path, kind: kind, sort: sort, first: pieces.count)
        if closed == nil, !open.isEmpty {
            if name == ".git" { open[open.count - 1].isProject = true }
            // CACHEDIR.TAG is met on the way.
            folder.isBuild = (Self.builds[name] != nil || [".venv", "venv"].contains(name)) && Self.isBuild(path)
            if name == ".git" || kind == .file || folder.isBuild { closed = open.count }
        }
        open.append(folder)
    }

    /// `file` is asked for only when it may become a piece.
    mutating func add(_ name: UnsafePointer<CChar>, _ bytes: Int, _ changed: Date, file: () -> (path: String, sort: FileKind)) {
        let last = open.count - 1
        open[last].bytes += bytes
        open[last].changed = max(open[last].changed, changed)
        guard closed == nil else { return }
        // In a second working copy, .git is a file.
        if strcmp(name, ".git") == 0 { open[last].isProject = true }
        if strcmp(name, "CACHEDIR.TAG") == 0 { open[last].isBuild = true }
        guard bytes >= HomeScan.floor else { return }
        let one = file()
        open[last].files.append(Piece(path: one.path, kind: .file, sort: one.sort, bytes: bytes, changed: changed))
    }

    mutating func leave() {
        var folder = open.removeLast()
        if closed == open.count { closed = nil }
        let kind = folder.kind ?? (closed != nil ? nil : folder.isBuild ? .build : folder.isProject ? .project : nil)
        let isPiece = kind != nil && !open.isEmpty && (kind != .file || folder.bytes >= HomeScan.floor)
        if isPiece {
            for index in folder.first..<pieces.count where pieces[index].inside == nil { pieces[index].inside = folder.path }
            // A package waits with the files: its folder may be a piece.
            let one = Piece(path: folder.path, kind: kind!, sort: folder.sort, bytes: folder.bytes, changed: folder.changed, hasGit: folder.isProject)
            if kind == .file { open[open.count - 1].files.append(one); open[open.count - 1].bytes += folder.bytes } else { pieces.append(Self.dated(one)) }
        } else if open.isEmpty {
            pieces += folder.files.map(Self.dated)
        } else {
            let last = open.count - 1
            open[last].bytes += folder.bytes
            open[last].changed = max(open[last].changed, folder.changed)
            if open[last].files.isEmpty { swap(&open[last].files, &folder.files) } else { open[last].files += folder.files }
        }
    }

    private static func dated(_ piece: Piece) -> Piece {
        var piece = piece
        let known = try? URL(fileURLWithPath: piece.path).resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
        piece.added = known?.addedToDirectoryDate ?? known?.creationDate ?? piece.changed
        return piece
    }
}

/// What is outside of the user's own folders. Read less often.
struct Hidden: Codable, Sendable {
    var pieces: [Piece] = []
    var date = Date.now
}

/// Where apps and tools keep things out of sight. Not all of Library: macOS would ask about the folders of other apps.
struct Place: Sendable {
    let folder: URL
    let kind: Piece.Kind

    static func all(home: URL) -> [Place] {
        func own(_ name: Int32) -> URL? {
            var path = [CChar](repeating: 0, count: Int(PATH_MAX))
            return confstr(name, &path, path.count) > 0 ? URL(fileURLWithPath: String(cString: path)) : nil
        }
        let library = home.appending(path: "Library")
        return [Place(folder: library.appending(path: "Application Support"), kind: .appData), Place(folder: library.appending(path: "Caches"), kind: .cache),
                Place(folder: library.appending(path: "Developer"), kind: .developer), Place(folder: library.appending(path: "pnpm"), kind: .tool),
                Place(folder: URL(fileURLWithPath: "/private/tmp"), kind: .temporary)]
            + [own(_CS_DARWIN_USER_TEMP_DIR).map { Place(folder: $0, kind: .temporary) }, own(_CS_DARWIN_USER_CACHE_DIR).map { Place(folder: $0, kind: .cache) }].compactMap { $0 }
    }

    /// macOS asks the person before anyone reads what Music and TV keep in Caches. Apple's own folders are small: none is read.
    private static func isApples(_ name: String) -> Bool { name.hasPrefix("com.apple.") }

    /// What a folder of Library takes on the disk.
    static func weight(of folder: URL) -> Int {
        let inside = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return inside.filter { !isApples($0.lastPathComponent) }.reduce(0) { $0 + HomeScan.weight(of: $1) }
    }

    /// Each folder right inside is a piece, and so are the projects and the builds further down.
    func read() -> [Piece] {
        let policy = HomeScan.stopDownloads()
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, policy) }
        var roots: [UnsafeMutablePointer<CChar>?] = [strdup(folder.path), nil]
        defer { free(roots[0]) }
        // COMFOLLOW: /tmp is a link.
        guard let tree = fts_open(&roots, FTS_PHYSICAL | FTS_COMFOLLOW | FTS_NOCHDIR | FTS_XDEV, nil) else { return [] }
        defer { fts_close(tree) }
        var cutter = Cutter(), deep: Int16 = 1
        while let entry = fts_read(tree) {
            let level = entry.pointee.fts_level
            switch Int32(entry.pointee.fts_info) {
            case FTS_D:
                let path = String(cString: entry.pointee.fts_path)
                if level == 1, Self.isApples((path as NSString).lastPathComponent) { fts_set(tree, entry, FTS_SKIP); cutter.enter(path); continue }
                // Claude Code keeps one folder per project, then one per conversation: "claude-501/shop-app/4f2a…".
                if level == 1 { deep = kind == .temporary && (path as NSString).lastPathComponent.wholeMatch(of: /claude-\d+/) != nil ? 3 : 1 }
                cutter.enter(path, as: level == deep ? kind : nil)
            // A folder that can’t be read ends with FTS_DNR.
            case FTS_DP, FTS_DNR: cutter.leave()
            case FTS_F:
                guard let info = entry.pointee.fts_statp?.pointee else { continue }
                // fts ends its names after the struct: Swift only sees the first letter.
                let name = UnsafeRawPointer(entry).advanced(by: MemoryLayout<FTSENT>.offset(of: \.fts_name)!).assumingMemoryBound(to: CChar.self)
                cutter.add(name, Int(info.st_blocks) * 512, info.latest) {
                    let path = String(cString: entry.pointee.fts_path)
                    return (path, FileKind((path as NSString).pathExtension.lowercased(), size: Int(info.st_size)))
                }
            default: continue
            }
        }
        return cutter.pieces
    }
}
