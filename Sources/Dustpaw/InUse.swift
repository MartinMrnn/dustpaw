import Darwin
import Foundation

/// The folders where a program of this person works, has a file open, or comes from.
struct InUse: Sendable {
    private let paths: Set<String>
    init(_ paths: Set<String>) { self.paths = Set(paths.map(plain)) }

    /// Nil when macOS does not answer for one of them: then nobody can tell.
    static func read() -> InUse? {
        // More than enough: the list may grow in the meantime.
        var pids = [pid_t](repeating: 0, count: Int(max(0, proc_listpids(UInt32(PROC_UID_ONLY), getuid(), nil, 0))) / 4 + 256)
        let count = Int(proc_listpids(UInt32(PROC_UID_ONLY), getuid(), &pids, Int32(pids.count * 4))) / 4
        guard count > 0 else { return nil }
        var paths = Set<String>()
        // Dustpaw itself is reading these folders.
        for pid in pids.prefix(count) where pid > 0 && pid != getpid() {
            var works = proc_vnodepathinfo()
            guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &works, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0 else {
                // It ended since the list.
                if errno == ESRCH { continue }
                return nil
            }
            paths.insert(text(&works.pvi_cdir.vip_path))
            // Its own file and the libraries it has loaded. 22 only stops at files: 8 times faster than the public one, which is there in case a macOS drops it.
            for flavor in [22, PROC_PIDREGIONPATHINFO] {
                var region = proc_regionwithpathinfo(), at: UInt64 = 0
                while proc_pidinfo(pid, flavor, at, &region, Int32(MemoryLayout<proc_regionwithpathinfo>.size)) > 0 {
                    paths.insert(text(&region.prp_vip.vip_path))
                    let next = region.prp_prinfo.pri_address &+ region.prp_prinfo.pri_size
                    guard next > at else { break }
                    at = next
                }
                if at > 0 { break }
            }
            let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0), one = MemoryLayout<proc_fdinfo>.size
            guard size > 0 else { continue }
            var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / one)
            let got = Int(proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &files, size)) / one
            for file in files.prefix(max(0, got)) where file.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
                var info = vnode_fdinfowithpath()
                if proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, Int32(MemoryLayout<vnode_fdinfowithpath>.size)) > 0 { paths.insert(text(&info.pvip.vip_path)) }
            }
        }
        return InUse(paths)
    }
    private static func text<T>(_ letters: inout T) -> String { withUnsafeBytes(of: &letters) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }

    func holds(_ folder: String) -> Bool {
        let folder = plain(folder)
        return paths.contains { $0 == folder || $0.hasPrefix(folder + "/") }
    }
}

/// macOS says "/private/tmp" where everyone else says "/tmp".
func plain(_ path: String) -> String { path.hasPrefix("/private/") && path.contains(/^\/private\/(?:tmp|var|etc)(?:\/|$)/) ? String(path.dropFirst(8)) : path }
