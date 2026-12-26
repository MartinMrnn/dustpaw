import CoreServices
import CryptoKit
import Foundation
import UniformTypeIdentifiers

/// What a file is for, as in the storage settings of macOS.
enum FileKind: String, Codable, Sendable {
    case documents = "Documents", photos = "Photos", music = "Music", videos = "Videos", developer = "Developer"

    init(_ ending: String, size: Int) {
        let type = UTType(filenameExtension: ending)
        // For macOS, TypeScript is a film: some cameras use the same endings.
        if ["ts", "mts"].contains(ending) { self = size > 50_000_000 ? .videos : .developer }
        else if ending == "photoslibrary" || type?.conforms(to: .image) == true { self = .photos }
        else if ending == "musiclibrary" || type?.conforms(to: .audio) == true { self = .music }
        else if ending == "tvlibrary" || type?.conforms(to: .audiovisualContent) == true { self = .videos }
        else { self = .documents }
    }
}

/// A file, or a folder the Finder shows as one file.
struct FileItem: Identifiable, Equatable, Codable, Sendable {
    let path: String
    /// What it takes on the disk: nothing for a file that stayed in iCloud.
    var size: Int
    /// What it holds: identical files share it, whatever they take on the disk.
    let length: Int
    var changed: Date
    /// The last time it was changed, added to its folder or opened.
    var used = Date.distantPast
    /// The day it arrived here, whatever the date its author gave it.
    var added = Date.distantPast
    /// What it says of where it comes from.
    var origin: Origin?
    let kind: FileKind
    let inode: UInt64
    let isPackage: Bool
    let isHidden: Bool
    /// Duplicates only: the same for all copies, even once the first one is gone.
    var group = ""
    var id: String { path }

    /// Not changed since it was read.
    private var isAsRead: Bool {
        var info = stat()
        return lstat(path, &info) == 0 && Int(info.st_size) == length && info.latest == changed
    }
    /// Another copy is really there: the last one must stay.
    func hasTwin(in group: [FileItem]) -> Bool { isAsRead && group.contains { $0 != self && $0.isAsRead } }
}

/// Where a file comes from, when macOS or a camera wrote it in the file.
enum Origin: Hashable, Codable, Sendable {
    case screen, camera(String), site(String)

    /// The notes macOS leaves on a file, then what a camera says of itself.
    init?(_ path: String, kind: FileKind) {
        if Self.note("kMDItemIsScreenCapture", on: path) as? Bool == true { self = .screen; return }
        // The page comes after the address of the file itself.
        if let from = Self.note("kMDItemWhereFroms", on: path) as? [String], let host = from.reversed().lazy.compactMap({ URL(string: $0) }).filter({ $0.scheme?.hasPrefix("http") == true }).compactMap({ $0.host() }).first {
            self = .site(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host); return
        }
        guard kind == .videos || kind == .photos, let known = MDItemCreate(nil, path as CFString), let model = MDItemCopyAttribute(known, kMDItemAcquisitionModel) as? String, !model.isEmpty else { return nil }
        self = .camera(model)
    }
    private static func note(_ name: String, on path: String) -> Any? {
        let name = "com.apple.metadata:" + name, size = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0, size < 1 << 20 else { return nil }
        var data = Data(count: size)
        guard data.withUnsafeMutableBytes({ getxattr(path, name, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }) == size else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil)
    }
}

struct AppItem: Identifiable, Equatable, Codable, Sendable {
    let path: String
    let version: String?
    let size: Int
    /// The day it was added or updated.
    let changed: Date
    /// macOS only knows it for some apps.
    let opened: Date?
    /// From the App Store or an installer: only the Finder can ask for it.
    let needsPassword: Bool
    var id: String { path }

    /// An update of macOS puts the apps back, all in the same minute: that day says nothing, and what they say of themselves tells more.
    static func arrival(_ added: Date, among all: [Date], changed: Date, created: Date) -> Date {
        max(changed, all.count { abs($0.timeIntervalSince(added)) < 60 } < 5 ? added : created)
    }
}

/// What is in the home folder. Everything here reads, nothing writes.
struct HomeScan: Codable, Sendable {
    /// Everything from 1 MB up.
    var items: [FileItem] = []
    /// The folders that could not be read, and whether macOS is the one that said no.
    var refused: [Refusal] = []
    /// What everything weighs, small files too. In a home folder, what is hidden belongs to developer tools.
    var kinds: [FileKind: Int] = [:]
    /// The biggest folder of many Macs, and macOS keeps it to itself.
    var hidesPhotos: Bool { refused.contains { $0.path.hasSuffix(".photoslibrary") } }
    /// The same things, cut the way someone thinks of them.
    var pieces: [Piece] = []
    var date = Date.now

    struct Refusal: Hashable, Codable, Sendable { let path: String; let isProtected: Bool }
    static let floor = 1_000_000

    /// Listing or reading a file that stayed in iCloud would download it. For this thread; returns what to put back.
    static func stopDownloads() -> Int32 {
        let policy = getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        return policy
    }

    /// `progress` gets the number of files seen so far, and the ones to show.
    static func read(_ home: URL, progress: (Int, [FileItem]) -> Void = { _, _ in }) -> HomeScan {
        let policy = stopDownloads()
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, policy) }

        var scan = HomeScan(), seen = 0
        var package: (item: FileItem, level: Int16, isWhole: Bool)?
        let root = home.path
        func isHidden(_ path: String) -> Bool { path.dropFirst(root.count).contains("/.") }
        // Asking macOS what an ending means is slow: once each.
        var known: [String: FileKind] = [:]
        func kind(_ path: String, _ size: Int) -> FileKind {
            let ending = (path as NSString).pathExtension.lowercased(), kind = known[ending] ?? FileKind(ending, size: size)
            // The size decides for these two.
            if !["ts", "mts"].contains(ending) { known[ending] = kind }
            return kind
        }
        func count(_ path: String, _ size: Int, _ isHidden: Bool) { scan.kinds[isHidden ? .developer : kind(path, size), default: 0] += size }
        var cutter = Cutter()
        /// In `node_modules` and `.git`, a file is not worth a line: only the weight of the whole counts.
        var skipped: Int16?

        // fts brings the size and dates along: much faster than FileManager on a whole home folder.
        var roots: [UnsafeMutablePointer<CChar>?] = [strdup(root), nil]
        defer { free(roots[0]) }
        // COMFOLLOW: the home folder itself may be a link to another disk.
        guard let tree = fts_open(&roots, FTS_PHYSICAL | FTS_COMFOLLOW | FTS_NOCHDIR | FTS_XDEV, nil) else { return scan }
        defer { fts_close(tree) }
        while let entry = fts_read(tree) {
            let level = entry.pointee.fts_level
            switch Int32(entry.pointee.fts_info) {
            // A folder that stayed in iCloud takes nothing here: it is not a refusal.
            case FTS_DNR where entry.pointee.fts_errno == EDEADLK: cutter.leave()
            case FTS_DNR:
                // It takes the place of FTS_DP.
                cutter.leave()
                if skipped == level { skipped = nil }
                let path = String(cString: entry.pointee.fts_path)
                scan.refused.append(Refusal(path: package?.item.path ?? path, isProtected: entry.pointee.fts_errno == EPERM))
                // Better named as missing than listed with a size that is too small.
                package?.isWhole = false
                if package?.level == level { package = nil }
            case FTS_DP:
                cutter.leave()
                if skipped == level { skipped = nil }
                if let done = package, done.level == level {
                    if done.isWhole, done.item.size >= floor { scan.items.append(done.item) }
                    count(done.item.path, done.item.size, done.item.isHidden)
                    package = nil
                }
            case FTS_D:
                let path = String(cString: entry.pointee.fts_path), name = (path as NSString).lastPathComponent
                if level == 1, ["Library", "Applications", ".Trash"].contains(name) { fts_set(tree, entry, FTS_SKIP); cutter.enter(path); continue }
                var isPackage = false
                defer { cutter.enter(path, as: isPackage ? .file : level == 1 && name.hasPrefix(".") ? .tool : nil, sort: isPackage ? kind(path, 0) : nil) }
                guard level > 0, package == nil, skipped == nil, let info = entry.pointee.fts_statp?.pointee else { continue }
                if ["node_modules", ".git"].contains(name) {
                    skipped = level
                } else if name.dropFirst().contains("."), (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isPackageKey]))?.isPackage == true {
                    package = (FileItem(path: path, size: 0, length: 0, changed: info.latest, kind: kind(path, 0), inode: info.st_ino, isPackage: true, isHidden: isHidden(path)), level, true)
                    isPackage = true
                }
            case FTS_F:
                seen += 1
                if seen.isMultiple(of: 5000) { progress(seen, scan.items) }
                guard let info = entry.pointee.fts_statp?.pointee else { continue }
                let size = Int(info.st_blocks) * 512
                let name = UnsafeRawPointer(entry).advanced(by: MemoryLayout<FTSENT>.offset(of: \.fts_name)!).assumingMemoryBound(to: CChar.self)
                cutter.add(name, size, info.latest) { let path = String(cString: entry.pointee.fts_path); return (path, kind(path, size)) }
                if skipped != nil { continue }
                if package != nil {
                    package!.item.size += size
                    package!.item.changed = max(package!.item.changed, info.latest)
                } else {
                    let path = String(cString: entry.pointee.fts_path), isHidden = isHidden(path)
                    count(path, size, isHidden)
                    if size >= floor { scan.items.append(FileItem(path: path, size: size, length: Int(info.st_size), changed: info.latest, kind: kind(path, size), inode: info.st_ino, isPackage: false, isHidden: isHidden)) }
                }
            default: continue
            }
        }
        scan.pieces = cutter.pieces
        scan.items.sort { $0.size > $1.size }
        for index in scan.items.indices {
            let item = scan.items[index], known = try? URL(fileURLWithPath: item.path).resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
            scan.items[index].added = known?.addedToDirectoryDate ?? known?.creationDate ?? item.changed
            // What an app put out of sight says nothing of use, and there may be thousands.
            guard !item.isHidden else { scan.items[index].used = item.changed; continue }
            // An unzipped file keeps the date of its author: when it arrived here counts too, and when it was opened, if known.
            scan.items[index].used = max(item.changed, known?.addedToDirectoryDate ?? item.changed, lastOpened(item.path) ?? item.changed)
            scan.items[index].origin = Origin(item.path, kind: item.kind)
        }
        scan.refused = Array(Set(scan.refused)).sorted { $0.path < $1.path }
        return scan
    }

    /// The files with the very same content, biggest first. `comparing` gets how many share their size with another.
    static func copies(in items: [FileItem], comparing: (Int) -> Void = { _ in }) -> [[FileItem]] {
        // A file may have left for iCloud since the scan.
        let policy = stopDownloads()
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, policy) }
        func groups<Key: Hashable>(_ files: [FileItem], by key: (FileItem) -> Key?) -> [[FileItem]] {
            Dictionary(grouping: files, by: key).filter { $0.key != nil && $0.value.count > 1 }.map(\.value)
        }
        // Two names for one file are not two copies.
        let files = Dictionary(grouping: items.filter { !$0.isPackage }, by: \.inode).values.map { $0.min { $0.path < $1.path }! }
        let sameLength = groups(files) { $0.length }
        comparing(sameLength.reduce(0) { $0 + $1.count })
        return sameLength
            .flatMap { groups($0) { digest(of: $0.path, upTo: 65_536) } }
            .flatMap { groups($0) { digest(of: $0.path, upTo: .max) } }
            // The plainest name first: "photo.jpg" before "photo copy.jpg".
            .map { $0.sorted { (($0.path as NSString).lastPathComponent.count, $0.path) < (($1.path as NSString).lastPathComponent.count, $1.path) } }
            .map { copies in copies.map { var copy = $0; copy.group = copies[0].path; return copy } }
            .sorted { ($0[0].length, $1[0].path) > ($1[0].length, $0[0].path) }
    }

    /// Nil when the file cannot be read. One buffer for the whole file: a film must not fill the memory.
    private static func digest(of path: String, upTo limit: Int) -> SHA256Digest? {
        let file = Darwin.open(path, O_RDONLY)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var hash = SHA256(), left = limit, buffer = [UInt8](repeating: 0, count: min(limit, 1 << 20))
        while left > 0 {
            let count = Darwin.read(file, &buffer, min(left, buffer.count))
            guard count >= 0 else { return nil }
            if count == 0 { break }
            hash.update(data: buffer.prefix(count))
            left -= count
        }
        return hash.finalize()
    }

    /// The apps of these folders and of the folders right inside. Links lead to macOS's own.
    static func apps(in folders: [URL]) -> [AppItem] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        func inside(_ folder: URL) -> [URL] {
            ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? [])
                .filter { let v = try? $0.resourceValues(forKeys: keys); return v?.isDirectory == true && v?.isSymbolicLink != true }
        }
        let found = folders.flatMap(inside).flatMap { $0.pathExtension == "app" ? [$0] : inside($0).filter { $0.pathExtension == "app" } }.map { app in
            (app, days: try? app.resourceValues(forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey, .creationDateKey]))
        }
        let arrivals = found.compactMap { $0.days?.addedToDirectoryDate }
        return found.map { app, days in
            let known = MDItemCreateWithURL(nil, app as CFURL)
            return AppItem(path: app.path, version: Bundle(url: app)?.infoDictionary?["CFBundleShortVersionString"] as? String,
                           size: known.flatMap { MDItemCopyAttribute($0, "kMDItemPhysicalSize" as CFString) as? Int } ?? weight(of: app),
                           changed: AppItem.arrival(days?.addedToDirectoryDate ?? .distantPast, among: arrivals, changed: days?.contentModificationDate ?? .distantPast, created: days?.creationDate ?? .distantPast), opened: lastOpened(app.path),
                           needsPassword: ![app, app.deletingLastPathComponent()].allSatisfy { FileManager.default.isWritableFile(atPath: $0.path) })
        }.sorted { $0.size > $1.size }
    }
    /// What a file takes on the disk, or a folder with all it holds.
    static func weight(of item: URL) -> Int {
        let policy = stopDownloads()
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, policy) }
        func size(_ file: Any) -> Int { (try? (file as? URL)?.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0 }
        let files = FileManager.default.enumerator(at: item, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
        return files?.reduce(size(item)) { $0 + size($1) } ?? size(item)
    }

    /// macOS makes up a date for the files Spotlight does not follow. Only the real ones come with a count.
    static func lastOpened(_ path: String) -> Date? {
        guard let known = MDItemCreate(nil, path as CFString), MDItemCopyAttribute(known, "kMDItemUseCount" as CFString) != nil else { return nil }
        return MDItemCopyAttribute(known, kMDItemLastUsedDate) as? Date
    }

    /// Opening a program, a script or a Terminal profile could run commands.
    static func canOpen(_ path: String) -> Bool {
        guard let type = (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.contentTypeKey]))?.contentType else { return true }
        return !type.conforms(to: .unixExecutable) && !type.conforms(to: .script) && type.identifier != "com.apple.terminal.settings"
    }
}

extension stat {
    /// The last time something happened to it.
    var latest: Date { Date(timeIntervalSince1970: Double(max(st_mtimespec.tv_sec, st_birthtimespec.tv_sec))) }
}
