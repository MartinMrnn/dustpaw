import Foundation
import Security

/// One tool that runs by its name in a terminal, or the libraries of one Python.
struct Program: Identifiable, Sendable {
    enum Installer: String, Sendable { case homebrew = "Homebrew", npm, pnpm, bun = "Bun", uv, pipx, rust = "Rust", go = "Go", pip, rustup, nvm, fnm, pyenv, rbenv, mise, asdf, sdkman = "SDKMAN", apple = "Apple" }
    enum Use: Equatable, Sendable { case unknown, never, last(Date) }

    let name: String
    /// Nil when it left no note.
    let installer: Installer?
    /// Its folder, or the program itself.
    let file: URL
    var version: String?
    var about: String?
    /// What to type. For the libraries of a Python, the ones someone asked for.
    var commands: [String] = []
    var installed: Date?
    var use = Use.unknown
    /// What has to be weighed, when it is not its folder.
    var parts: [URL]?
    var neededBy: [String] = []
    /// How many others were installed for this one.
    var others = 0
    /// What goes to the Trash. Empty when its installer has its own way.
    var items: [URL] = []
    /// What its installer needs to delete it. It ends up in a terminal: nil unless each word is plain.
    var command: String?
    /// The same, to update it. It is also its name for good.
    var upgrade: String?
    /// Who signed it, for the ones without an installer.
    var maker: String?
    /// Its page on GitHub: "owner/name".
    var site: String?
    /// It does not come from the public shop of its installer: nobody else hears its name.
    var isPrivate = false
    /// The program a link leads to is no longer there.
    var isGone = false
    /// The AI tools with a connector that starts it.
    var tools: [Tool] = []
    /// It is a version of one.
    var language: Language?

    var id: String { file.path }
}

/// Finds the command line tools in the folders and the notes of what installed them. It runs none of them, and reads none of their settings: those can hold a key.
struct Programs: Sendable {
    let home: URL, root: URL
    /// `root` is "/", except in tests.
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, root: URL = URL(fileURLWithPath: "/")) { (self.home, self.root) = (home.resolvingSymlinksInPath(), root) }

    /// All but the languages. `gear` says which connectors start one of them.
    func all(_ gear: [Gear] = []) -> [Program] {
        var found = homebrew().filter { $0.language == nil } + npm() + global("Library/pnpm/global", .pnpm) + global(".bun/install", .bun) + uv() + pipx() + rust() + go() + libraries()
        found += loose(besides: found)
        // Dustpaw runs Mole: without it, nothing works.
        for index in found.indices where ["mole", "mo"].contains(found[index].name) && [nil, .homebrew].contains(found[index].installer) && !found[index].isGone { (found[index].neededBy, found[index].items, found[index].command) = (["Dustpaw"], [], nil) }
        return connected(found, gear)
    }
    /// With the connectors that start each one.
    func connected(_ found: [Program], _ gear: [Gear]) -> [Program] {
        var found = found
        for index in found.indices {
            let one = found[index]
            for connector in gear where connector.kind == .connector {
                guard case .here(let program?) = connector.start, one.installer != .pip, one.commands.contains(program) else { continue }
                found[index].neededBy.append("The connector “\(connector.name)”, in \(connector.readers.map(\.name).formatted(.list(type: .and).locale(english)))")
                found[index].tools = Tool.allCases.filter { (one.tools + found[index].tools + connector.tools).contains($0) }
            }
        }
        return found
    }

    // MARK: one installer after the other

    func homebrew() -> [Program] {
        ["opt/homebrew/Cellar", "usr/local/Cellar"].map { root.appending(path: $0) }.flatMap { cellar -> [Program] in
            let formulas = inside(cellar).compactMap { folder -> (one: Program, asked: Bool, needs: [String])? in
                // An update can leave the old version there for a while.
                let kegs = inside(folder).compactMap { keg in json(keg.appending(path: "INSTALL_RECEIPT.json")).map { (keg, $0, $0["time"] as? Double ?? 0) } }.sorted { $0.2 > $1.2 }
                guard let (keg, note, time) = kegs.first else { return nil }
                let programs = kegs.flatMap { inside($0.0.appending(path: "bin")) }
                var one = Program(name: folder.lastPathComponent, installer: .homebrew, file: folder, version: keg.lastPathComponent)
                let recipe = text(keg.appending(path: ".brew/\(one.name).rb"))
                one.site = Self.site(recipe)
                one.language = Language(known: one.name)
                one.about = one.language?.about ?? recipe?.firstMatch(of: /\n\s*desc "((?:[^"\\]|\\.)*)"/).map { String($0.1.replacing(/\\(.)/) { $0.1 }) }
                one.commands = Set(programs.map(\.lastPathComponent)).sorted()
                one.installed = time > 0 ? Date(timeIntervalSince1970: time) : added(keg)
                one.use = Self.use(of: programs)
                (one.command, one.upgrade) = (Self.command("brew uninstall", [one.name]), Self.command("brew upgrade", [one.name]))
                // Homebrew no longer writes the second one.
                let asked = note["installed_on_request"] as? Bool ?? (note["installed_as_dependency"] as? Bool != true)
                let needs = (note["runtime_dependencies"] as? [[String: Any]] ?? []).compactMap { ($0["full_name"] as? String)?.split(separator: "/").last.map(String.init) }
                return (one, asked, needs)
            }
            let extra = Set(formulas.filter { !$0.asked }.map(\.one.name))
            // This app can come from Homebrew too, and it has a window. A language counts even when it only came along.
            return formulas.filter { ($0.asked || $0.one.language != nil) && $0.one.name != "dustpaw" }.map { formula in
                var one = formula.one
                one.others = extra.intersection(formula.needs).count
                one.neededBy = formulas.filter { $0.asked && $0.needs.contains(one.name) }.map(\.one.name)
                // Homebrew says no as long as something needs it.
                if !one.neededBy.isEmpty { one.command = nil }
                return one
            }
        }
    }

    func npm() -> [Program] {
        let own = [home.appending(path: ".npm-global"), root.appending(path: "usr/local"), root.appending(path: "opt/homebrew")]
        return (own + inside(home.appending(path: ".nvm/versions/node"))).flatMap { place -> [Program] in
            let shelf = place.appending(path: "lib/node_modules")
            // Some belong to the administrator: npm stops there without a password.
            let start = (FileManager.default.isWritableFile(atPath: shelf.path) ? "" : "sudo ") + "npm"
            let origins = json(shelf.appending(path: ".package-lock.json"))?["packages"] as? [String: [String: Any]] ?? [:]
            return inside(shelf).flatMap { $0.lastPathComponent.hasPrefix("@") ? inside($0) : [$0] }.compactMap { folder in
                let scope = folder.deletingLastPathComponent().lastPathComponent, name = (scope.hasPrefix("@") ? scope + "/" : "") + folder.lastPathComponent
                // They come with Node.
                return ["npm", "corepack"].contains(name) ? nil : package(name, .npm, in: folder, delete: Self.command(start + " uninstall -g --prefix", [short(place), name]), update: Self.command(start + " install -g --prefix", [short(place), name + "@latest"]),
                                                                          isPrivate: folder.resolvingSymlinksInPath().deletingLastPathComponent().path != folder.deletingLastPathComponent().resolvingSymlinksInPath().path || (origins["node_modules/\(name)"]?["resolved"] as? String).map { !$0.hasPrefix("http") } ?? false)
            }
        }
    }

    /// pnpm and Bun write what was asked for in a list of their own.
    private func global(_ path: String, _ installer: Program.Installer) -> [Program] {
        inside(home.appending(path: path)).flatMap { folder in
            (json(folder.appending(path: "package.json"))?["dependencies"] as? [String: Any] ?? [:]).sorted { $0.key < $1.key }.compactMap { name, version in
                // "file:…", "github:…": not a number.
                package(name, installer, in: folder.appending(path: "node_modules/\(name)").resolvingSymlinksInPath(), delete: Self.command(installer == .bun ? "bun remove -g" : "pnpm remove -g", [name]),
                        update: Self.command(installer == .bun ? "bun add -g" : "pnpm add -g", [name + "@latest"]), isPrivate: (version as? String)?.contains(/[:\/]/) ?? true)
            }
        }
    }

    private func package(_ name: String, _ installer: Program.Installer, in folder: URL, delete: String?, update: String?, isPrivate: Bool) -> Program? {
        guard let note = json(folder.appending(path: "package.json")) else { return nil }
        // One program can be written without its name.
        let programs = note["bin"] as? [String: String] ?? (note["bin"] as? String).map { [String(name.split(separator: "/").last ?? ""): $0] } ?? [:]
        var one = Program(name: name, installer: installer, file: folder, version: note["version"] as? String, about: note["description"] as? String)
        one.commands = programs.keys.sorted()
        one.installed = added(folder)
        one.use = Self.use(of: programs.values.map { folder.appending(path: $0) })
        (one.command, one.upgrade, one.isPrivate) = (delete, update, isPrivate)
        one.site = Self.site((note["repository"] as? [String: Any])?["url"] as? String ?? note["repository"] as? String)
        return one
    }

    private func uv() -> [Program] {
        inside(home.appending(path: ".local/share/uv/tools")).compactMap { folder in
            // Only the names: the rest can hold the address of a private shop.
            text(folder.appending(path: "uv-receipt.toml")).map { note in
                python(folder, .uv, commands: note.matches(of: /name = "([^"]+)", install-path/).map { String($0.1) }, delete: "uv tool uninstall", update: "uv tool upgrade", isPrivate: note.contains(/\b(?:git|url|path|directory|editable|index|index-url|extra-index-url|find-links)\s*=/))
            }
        }
    }

    private func pipx() -> [Program] {
        ["Library/Application Support/pipx", ".local/pipx", ".local/share/pipx"].flatMap { inside(home.appending(path: $0 + "/venvs")) }.compactMap { folder in
            json(folder.appending(path: "pipx_metadata.json")).map { note in
                python(folder, .pipx, commands: (note["main_package"] as? [String: Any])?["apps"] as? [String] ?? [], delete: "pipx uninstall", update: "pipx upgrade", isPrivate: (note["main_package"] as? [String: Any])?["pip_args"] as? [String] ?? [] != [])
            }
        }
    }

    /// Each has a whole environment of its own.
    private func python(_ folder: URL, _ installer: Program.Installer, commands: [String], delete: String, update: String, isPrivate: Bool) -> Program {
        var one = Program(name: folder.lastPathComponent, installer: installer, file: folder)
        let own = inside(folder.appending(path: "lib")).flatMap { libraries(in: $0.appending(path: "site-packages")) }.first { Self.plain($0.name) == Self.plain(one.name) }
        (one.version, one.about) = (own?.version, own?.about)
        one.commands = commands.sorted()
        one.installed = added(folder)
        one.use = Self.use(of: commands.map { folder.appending(path: "bin/\($0)") })
        (one.command, one.upgrade) = (Self.command(delete, [one.name]), Self.command(update, [one.name]))
        (one.site, one.isPrivate) = (own?.site, isPrivate || own?.isPrivate ?? false)
        return one
    }

    private func rust() -> [Program] {
        let bin = home.appending(path: ".cargo/bin")
        // "ripgrep 14.1.1 (registry+https://…)": the address stays here.
        var found = (json(home.appending(path: ".cargo/.crates2.json"))?["installs"] as? [String: [String: Any]] ?? [:]).sorted { $0.key < $1.key }.compactMap { key, note -> Program? in
            let words = key.split(separator: " ").map(String.init), commands = (note["bins"] as? [String] ?? []).sorted(), files = commands.map { bin.appending(path: $0) }.filter(\.isThere)
            guard words.count > 1, let file = files.first else { return nil }
            return Program(name: words[0], installer: .rust, file: file, version: words[1], commands: commands, installed: added(file), use: Self.use(of: files), parts: files, command: Self.command("cargo uninstall", [words[0]]),
                           upgrade: Self.command("cargo install", [words[0]]), isPrivate: !key.contains("crates.io-index"))
        }
        let rustup = bin.appending(path: "rustup")
        if rustup.isThere {
            // The others are links to it. It takes the whole folder with it. The versions of Rust in there have lines of their own.
            let commands = inside(bin).filter { $0.resolvingSymlinksInPath().path == rustup.resolvingSymlinksInPath().path }.map(\.lastPathComponent)
            found.append(Program(name: "rustup", installer: .rust, file: rustup, about: "Installs the versions of Rust, and what builds programs with it.", commands: commands, installed: added(rustup), use: Self.use(of: [rustup]),
                                 parts: [rustup] + inside(home.appending(path: ".rustup")).filter { $0.lastPathComponent != "toolchains" }, neededBy: found.map(\.name), command: "rustup self uninstall"))
        }
        return found
    }

    private func go() -> [Program] {
        inside(home.appending(path: "go/bin")).filter(isProgram).map { Program(name: $0.lastPathComponent, installer: .go, file: $0, commands: [$0.lastPathComponent], installed: added($0), use: Self.use(of: [$0]), items: [$0]) }
    }

    /// The libraries every script of one Python can use: one line for all of them.
    private func libraries() -> [Program] {
        inside(home.appending(path: "Library/Python")).compactMap { folder in
            let version = folder.lastPathComponent, all = libraries(in: folder.appending(path: "lib/python/site-packages"))
            guard !all.isEmpty else { return nil }
            // An old pip does not say which ones were asked for.
            let asked = all.contains(where: \.asked) ? all.filter(\.asked) : all, names = asked.map(\.name).sorted()
            var one = Program(name: "Python \(version) libraries", installer: .pip, file: folder, about: "Python scripts on this Mac may use them. Nothing keeps a list of which ones do.", commands: names)
            one.others = all.count - asked.count
            // The Python of the developer tools answers to another name.
            let own = "Library/Frameworks/Python.framework/Versions/\(version)/bin/python\(version)", apple = "Library/Developer/CommandLineTools/Library/Frameworks/Python3.framework/Versions/\(version)"
            if let python = root.appending(path: own).isThere ? "/\(own)" : root.appending(path: apple).isThere ? "/usr/bin/python3" : nil {
                // Which ones is for later: pip will say.
                one.command = Self.command("\(python) -m pip uninstall", names)
                one.upgrade = one.command.map { _ in "\(python) -m pip install --user --upgrade" }
            }
            return one
        }
    }

    private func libraries(in folder: URL) -> [(name: String, version: String?, about: String?, asked: Bool, site: String?, isPrivate: Bool)] {
        inside(folder).filter { $0.pathExtension == "dist-info" }.compactMap { note in
            // Its fields come first, then an empty line and a long text.
            guard let fields = text(note.appending(path: "METADATA"))?.split(separator: /\r?\n\r?\n/, maxSplits: 1).first else { return nil }
            func field(_ name: String) -> String? { fields.split(whereSeparator: \.isNewline).first { $0.hasPrefix(name + ": ") }.map { String($0.dropFirst(name.count + 2)) } }
            return field("Name").map { ($0, field("Version"), field("Summary"), note.appending(path: "REQUESTED").isThere, Self.site(String(fields)), note.appending(path: "direct_url.json").isThere) }
        }
    }

    /// What was put in ~/.local/bin without an installer known here.
    private func loose(besides found: [Program]) -> [Program] {
        let known = found.map { $0.file.resolvingSymlinksInPath().path + "/" } + [".local/share/uv", ".npm-global", ".nvm", ".cargo", "Library/pnpm", ".bun"].map { home.appending(path: $0).path + "/" }
        return inside(home.appending(path: ".local/bin")).compactMap { file in
            let real = file.resolvingSymlinksInPath(), isLink = (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) != nil
            var one = Program(name: file.lastPathComponent, installer: nil, file: file, commands: [file.lastPathComponent], installed: added(file))
            if isLink, !FileManager.default.fileExists(atPath: file.path) { (one.isGone, one.parts, one.items) = (true, [], [file]); return one }
            guard isProgram(real), !known.contains(where: (real.path + "/").hasPrefix) else { return nil }
            one.use = Self.use(of: [real])
            one.maker = Self.maker(of: real)
            // Behind a link, there may be a whole folder that nobody described.
            if isLink { one.parts = [] } else { one.items = [file] }
            return one
        }
    }

    // MARK: rules

    /// macOS dates a program each time it runs, by its name or through a link. Reading, copying or weighing it changes nothing.
    /// shortcut: the very first reading of a file counts too; it only makes someone keep a tool
    static func use(of programs: [URL]) -> Program.Use {
        let dates = programs.compactMap { Self.dates($0.resolvingSymlinksInPath()) }
        // Its installer opens it too, in the first hour.
        if let last = dates.filter({ $0.run.timeIntervalSince($0.added) > 3600 }).map(\.run).max() { return .last(last) }
        // It was moved here with an older date: that one may come from another Mac.
        return dates.isEmpty || dates.contains { $0.added.timeIntervalSince($0.run) > 3600 } ? .unknown : .never
    }

    /// The developer Apple gave the certificate to. The file is not read whole, and nothing goes online.
    static func maker(of program: URL) -> String? {
        var code: SecStaticCode?, rule: SecRequirement?, info: CFDictionary?
        guard SecStaticCodeCreateWithPath(program as CFURL, [], &code) == errSecSuccess, let code, SecRequirementCreateWithString("anchor apple generic" as CFString, [], &rule) == errSecSuccess,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSBasicValidateOnly), rule) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let leaf = ((info as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first else { return nil }
        return (SecCertificateCopySubjectSummary(leaf) as String?).flatMap(developer)
    }
    /// "Developer ID Application: Some Company, Inc. (AB12CD34EF)"
    static func developer(_ certificate: String) -> String? { certificate.wholeMatch(of: /Developer ID Application: (.+) \([A-Z0-9]{10}\)/).map { String($0.1) } }

    /// Nil when a name could mean something else to a terminal.
    static func command(_ start: String, _ name: String) -> String? { command("", [name]).map { start + $0.dropFirst() } }
    static func command(_ start: String, _ words: [String]) -> String? {
        words.allSatisfy { $0.wholeMatch(of: /(?:~\/)?[A-Za-z0-9@.\/_][A-Za-z0-9@.\/_+\-]*/) != nil } ? ([start] + words).joined(separator: " ") : nil
    }

    /// The first one it names.
    private static func site(_ text: String?) -> String? { text?.firstMatch(of: /github\.com[\/:]([\w\-]+\/[\w.\-]+)/).map { String($0.1.hasSuffix(".git") ? $0.1.dropLast(4) : $0.1) } }
    private static func plain(_ name: String) -> String { name.lowercased().replacing(/[-_.]+/, with: "-") }

    // MARK: files

    func inside(_ folder: URL) -> [URL] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted().map { folder.appending(path: $0) } }
    func text(_ file: URL) -> String? { try? String(contentsOf: file, encoding: .utf8) }
    private func json(_ file: URL) -> [String: Any]? { (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] }
    /// Not when it was made: an archive keeps the date of whoever packed it.
    func added(_ file: URL) -> Date? { Self.dates(file)?.added }
    private static func dates(_ file: URL) -> (added: Date, run: Date)? {
        guard let values = try? file.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey, .contentAccessDateKey]), let added = values.addedToDirectoryDate ?? values.creationDate, let run = values.contentAccessDate else { return nil }
        return (added, run)
    }
    private func isProgram(_ file: URL) -> Bool { (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true && FileManager.default.isExecutableFile(atPath: file.path) }
    private func short(_ folder: URL) -> String { folder.path.hasPrefix(home.path + "/") ? "~" + folder.path.dropFirst(home.path.count) : "/" + folder.path.dropFirst(root.path.count).drop { $0 == "/" } }
}

extension Program {
    enum Signal: Equatable { case never(Date), unused(Date), gone }

    /// Only what the disk can prove.
    func signal(now: Date = .now) -> Signal? {
        if isGone { return .gone }
        func isOlder(_ date: Date, _ days: Int) -> Bool { Calendar.current.date(byAdding: .day, value: -days, to: now).map { date < $0 } ?? false }
        guard neededBy.isEmpty else { return nil }
        switch use {
        case .never: return installed.flatMap { isOlder($0, 30) ? .never($0) : nil }
        case .last(let day): return isOlder(day, 90) ? .unused(day) : nil
        case .unknown: return nil
        }
    }
}
