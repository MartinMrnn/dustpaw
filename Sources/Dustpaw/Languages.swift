import Foundation

/// What programs are written in. Several versions of one can live side by side.
enum Language: String, CaseIterable, Sendable {
    case python = "Python", node = "Node.js", rust = "Rust", swift = "Swift", go = "Go", ruby = "Ruby", java = "Java", php = "PHP"

    /// By the name Homebrew, mise or asdf gives it: "python@3.13", "nodejs".
    init?(known name: String) {
        switch name.prefix(while: { $0 != "@" }) {
        case "python": self = .python
        case "node", "nodejs": self = .node
        case "rust": self = .rust
        case "swift": self = .swift
        case "go", "golang": self = .go
        case "ruby": self = .ruby
        case "java", "openjdk": self = .java
        case "php": self = .php
        default: return nil
        }
    }

    var about: String {
        switch self {
        case .python: "For scripts, data and AI. Many tools need a version of it."
        case .node: "Runs JavaScript outside of a browser. npm comes with it."
        case .rust: "For fast programs. It builds them: they run without it."
        case .swift: "Made by Apple, for apps on the Mac and the iPhone."
        case .go: "For servers and tools. It builds them: they run without it."
        case .ruby: "For websites and scripts."
        case .java: "For servers and apps. Programs written in Java need it to run."
        case .php: "For websites."
        }
    }
    /// macOS dates them each time the language serves.
    fileprivate var programs: [String] { switch self { case .python: ["python3"]; case .node: ["node"]; case .rust: ["cargo", "rustc"]; case .swift: ["swift-frontend"]; case .go: ["go"]; case .ruby: ["ruby"]; case .java: ["java"]; case .php: ["php"] } }
    /// Where a project says which version it wants.
    fileprivate var wishes: [String] {
        switch self {
        case .python: [".python-version"]
        case .node: [".nvmrc", ".node-version"]
        case .rust: ["rust-toolchain.toml", "rust-toolchain"]
        case .swift: [".swift-version"]
        case .go: [".go-version"]
        case .ruby: [".ruby-version"]
        case .java: [".java-version"]
        case .php: [".php-version"]
        }
    }
    /// "3.13" for 3.13.12. From one to the next, code may stop working.
    func series(_ version: String) -> String { version.split(separator: ".").prefix(self == .node || self == .java ? 1 : 2).joined(separator: ".") }
}

extension Program {
    /// "Python 3.13.12", whatever its installer calls it.
    var title: String { language.map { [$0.rawValue, version.map { String($0.prefix { $0 != "_" }) }].compactMap { $0 }.joined(separator: " ") } ?? name }
}

/// The versions of each language. They are read from folders and notes: none of them is run.
extension Programs {
    /// What may count on one of them: the environments of Python, and the projects.
    struct Users: Sendable { var environments: [String] = [], projects: [(name: String, folder: URL)] = [] }

    func languages(_ gear: [Gear] = [], for users: Users = Users()) -> [Program] {
        let packages = npm(), apple = root.appending(path: "Library/Developer/CommandLineTools")
        var found = homebrew().filter { $0.language != nil } + shelves.flatMap { shelf in inside(shelf.folder).compactMap { version(of: shelf.language, at: $0, by: shelf.installer, delete: shelf.delete) } }
        found += [version(of: .go, at: root.appending(path: "usr/local/go"), by: nil), version(of: .swift, at: apple, by: .apple), nodeFromItsSite()].compactMap { $0 }
        for index in found.indices {
            let one = found[index]
            switch one.installer {
            case .apple:
                found[index].neededBy = ["Apple’s developer tools"]
                if one.language == .swift { found[index].parts = [apple.appending(path: "usr/lib/swift")] + inside(apple.appending(path: "usr/bin")).filter { $0.lastPathComponent.hasPrefix("swift") } }
            case .nvm:
                // They are in the list of tools, with their weight. They would leave with it.
                let own = packages.filter { $0.file.path.hasPrefix(one.file.path + "/") }.map(\.name)
                guard !own.isEmpty else { continue }
                let parts = inside(one.file).filter { $0.lastPathComponent != "lib" }, rest = ["npm", "corepack"].map { one.file.appending(path: "lib/node_modules/\($0)") }.filter(\.isThere)
                (found[index].neededBy, found[index].parts) = (own, parts + rest)
            case .uv:
                // Only its own builds, without options, and only the last of each series: uv leaves the old one next to the new one.
                guard let version = one.version, one.name.hasPrefix("cpython-"), !version.contains("+") else { continue }
                let series = Language.python.series(version), others = found.filter { $0.installer == .uv }.compactMap(\.version).filter { Language.python.series($0) == series }
                if !others.contains(where: { Newest.isNewer($0, than: version) }) { found[index].upgrade = Self.command("uv python upgrade", [series]) }
            default: break
            }
        }
        found = connected(needed(by: users, found), gear)
        for index in found.indices where !found[index].neededBy.isEmpty { found[index].command = nil }
        return found
    }

    /// Where each installer keeps its versions, a folder for each, and how it deletes one.
    private typealias Shelf = (folder: URL, installer: Program.Installer?, language: Language, delete: String?)
    private var shelves: [Shelf] {
        let own: [(String, Program.Installer?, Language, String?)] = [
            (".local/share/uv/python", .uv, .python, "uv python uninstall "), (".pyenv/versions", .pyenv, .python, "pyenv uninstall "), (".rustup/toolchains", .rustup, .rust, "rustup toolchain uninstall "), (".rbenv/versions", .rbenv, .ruby, "rbenv uninstall "),
            (".nvm/versions/node", .nvm, .node, "nvm uninstall "), (".local/share/fnm/node-versions", .fnm, .node, "fnm uninstall "), ("Library/Application Support/fnm/node-versions", .fnm, .node, "fnm uninstall "), (".sdkman/candidates/java", .sdkman, .java, "sdk uninstall java "),
            ("Library/Java/JavaVirtualMachines", nil, .java, nil), ("Library/Developer/Toolchains", nil, .swift, nil),
        ]
        let system: [(String, Program.Installer?, Language)] = [
            ("Library/Frameworks/Python.framework/Versions", nil, .python), ("Library/Developer/CommandLineTools/Library/Frameworks/Python3.framework/Versions", .apple, .python), ("Library/Java/JavaVirtualMachines", nil, .java), ("Library/Developer/Toolchains", nil, .swift),
        ]
        // These two keep all of them, one folder for each language.
        let shared: [(String, Program.Installer, String, String)] = [(".local/share/mise/installs", .mise, "mise uninstall ", "@"), (".asdf/installs", .asdf, "asdf uninstall ", " ")]
        var all: [Shelf] = own.map { (home.appending(path: $0), $1, $2, $3) }
        for (path, installer, language) in system { all.append((root.appending(path: path), installer, language, nil)) }
        for (path, installer, start, end) in shared {
            for folder in inside(home.appending(path: path)) { if let language = Language(known: folder.lastPathComponent) { all.append((folder, installer, language, start + folder.lastPathComponent + end)) } }
        }
        return all
    }

    /// Nil for a link to another one, and for a folder without its program.
    private func version(of language: Language, at folder: URL, by installer: Program.Installer?, delete: String? = nil) -> Program? {
        guard !isLink(folder), let files = ["bin", "installation/bin", "go/bin", "Contents/Home/bin", "usr/bin"].lazy.map({ bin in language.programs.map { folder.appending(path: "\(bin)/\($0)") }.filter(\.isThere) }).first(where: { !$0.isEmpty }) else { return nil }
        var one = Program(name: folder.lastPathComponent, installer: installer, file: folder, version: number(of: language, at: folder, files[0]), about: language.about, installed: added(folder), use: Self.use(of: files), language: language)
        one.command = delete.flatMap { start in Self.command(start, one.name) }
        if installer == nil { one.maker = Self.maker(of: files[0].resolvingSymlinksInPath()) }
        return one
    }
    /// Most folders are called after it. The others hold a note.
    private func number(of language: Language, at folder: URL, _ program: URL) -> String? {
        let above = program.deletingLastPathComponent().deletingLastPathComponent(), name = folder.lastPathComponent
        switch language {
        case .rust:
            // A long list of all that Rust is made of.
            let start = "[pkg.rust]\nversion = \"", list = text(folder.appending(path: "lib/rustlib/multirust-channel-manifest.toml"))
            return list.flatMap { list in list.range(of: start).map { String(list[$0.upperBound...].prefix { $0 != " " && $0 != "\"" }) } } ?? String(name.prefix { $0 != "-" })
        case .swift:
            let note = inside(folder.appending(path: "usr/lib/swift/pm/ManifestAPI/PackageDescription.swiftmodule")).first { $0.pathExtension == "swiftinterface" }
            if let known = note.flatMap(text)?.firstMatch(of: /Swift version (\d[\w.]*)/) { return String(known.1) }
        case .java: if let known = text(above.appending(path: "release"))?.firstMatch(of: /JAVA_VERSION="([^"]+)"/) { return String(known.1) }
        case .go: if let known = text(above.appending(path: "VERSION"))?.firstMatch(of: /go(\d[\w.]*)/) { return String(known.1) }
        case .python: if let known = NSDictionary(contentsOf: folder.appending(path: "Resources/Info.plist"))?["CFBundleShortVersionString"] as? String { return known }
        default: break
        }
        return name.firstMatch(of: /\d+(?:\.\d+)*[\w+.]*/).map { String($0.0) }
    }
    /// Its installer leaves it among the programs of everyone.
    private func nodeFromItsSite() -> Program? {
        let place = root.appending(path: "usr/local"), file = place.appending(path: "bin/node")
        guard file.isThere, !isLink(file), let note = text(place.appending(path: "include/node/node_version.h")) else { return nil }
        return Program(name: "node", installer: nil, file: file, version: note.matches(of: /#define NODE_(?:MAJOR|MINOR|PATCH)_VERSION (\d+)/).map { String($0.1) }.joined(separator: "."), about: Language.node.about, installed: added(file), use: Self.use(of: [file]),
                       parts: [file] + ["include/node", "lib/node_modules/npm", "lib/node_modules/corepack"].map { place.appending(path: $0) }.filter(\.isThere), maker: Self.maker(of: file), language: .node)
    }

    /// Says what would stop working without each version.
    private func needed(by users: Users, _ found: [Program]) -> [Program] {
        var found = found
        func add(_ name: String, to index: Int) { if !found[index].neededBy.contains(name) { found[index].neededBy.append(name) } }
        let tools = [".local/share/uv/tools", "Library/Application Support/pipx/venvs", ".local/pipx/venvs", ".local/share/pipx/venvs"].flatMap { inside(home.appending(path: $0)) }.map { ($0.lastPathComponent, $0) }
        let environments = users.environments.map { path -> (String, URL) in
            let folder = URL(fileURLWithPath: path), above = folder.deletingLastPathComponent()
            return ([".venv", "venv"].contains(folder.lastPathComponent) && above.path != home.path ? above.lastPathComponent : folder.lastPathComponent, folder)
        }
        let places = found.map { $0.language == .python ? $0.file.resolvingSymlinksInPath().path + "/" : nil }
        for (name, folder) in tools + environments {
            // An environment is a few links to the Python it was made with.
            guard let note = text(folder.appending(path: "pyvenv.cfg"))?.firstMatch(of: /(?:^|\n)home *= *([^\r\n]+)/) else { continue }
            let python = URL(fileURLWithPath: String(note.1)).resolvingSymlinksInPath().path + "/"
            if let index = places.firstIndex(where: { $0.map(python.hasPrefix) ?? false }) { add(name, to: index) }
        }
        for project in users.projects {
            for language in Language.allCases where found.contains(where: { $0.language == language }) {
                guard let wish = language.wishes.lazy.compactMap({ text(project.folder.appending(path: $0)) }).first else { continue }
                // "3.12", "v22", "channel = "1.75"". A word such as "stable" names no version.
                guard let number = wish.split(whereSeparator: \.isNewline).lazy.filter({ !$0.hasPrefix("#") }).compactMap({ $0.firstMatch(of: /\d+(?:\.\d+)*/) }).first else { continue }
                let asked = number.0.split(separator: "."), all = found.indices.filter { found[$0].language == language && (found[$0].version ?? "").split(separator: ".").starts(with: asked) }
                guard let last = all.compactMap({ found[$0].version }).max(by: { Newest.isNewer($1, than: $0) }) else { continue }
                for index in all where found[index].version == last { add(project.name, to: index) }
            }
        }
        return found
    }
    private func isLink(_ file: URL) -> Bool { (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) != nil }
}
