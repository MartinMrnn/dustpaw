import AppKit
import SwiftUI
import Testing
@testable import Dustpaw

private func talk(_ tool: Tool, _ folder: String?, _ used: Date? = .now - 40 * 86_400) -> Conversation {
    Conversation(tool: tool, key: UUID().uuidString, title: "Login", folder: folder, started: nil, used: used, bytes: 1, file: URL(fileURLWithPath: "/nowhere"))
}

@Test func eachKindSaysWhatGoesAndWhatStays() {
    let copy = Removal(.copy, isOne: true, project: "shop", site: "GitHub")
    #expect(copy.why == ["All the work in it is already in the main version of shop, on GitHub.", "No app is working in it, and no conversation has for 30 days."])
    #expect(copy.goes == ["The copy goes, build files included.", "An AI tool makes a new one when it needs it."] && copy.stays == ["Nothing changes in shop."] && copy.talks.isEmpty)
    let project = Removal(.project, isOne: true, site: "GitHub", talks: [.claude: 1])
    #expect(project.goes == ["The whole project goes, build files included.", "To work on it again, download it from GitHub."])
    #expect(project.stays == ["The project stays on GitHub.", "The text of the conversation stays on this Mac."])
    #expect(!Removal(.project, isOne: true).goes[1].contains("GitHub"), "the site is not a known one")
    #expect(Removal(.build).stays == ["Your code and your conversations don’t change."] && Removal(.temporary, hasRepos: true).stays[0] == "Nothing changes in your other projects.")
    // One idea per line, and no word that needs a developer.
    for kind in [Leftover.Kind.copy, .project, .build, .temporary] {
        for isOne in [true, false] {
            let all = Removal(kind, isOne: isOne, hasRepos: true, talks: [.claude: 3, .codex: 1]), lines = all.why + all.goes + all.stays + all.talks
            #expect(Set(lines).count == lines.count && lines.allSatisfy { $0.hasSuffix(".") && $0.count <= 125 }, "\(lines)")
            for word in ["branch", "commit", "repo", "Git ", "worktree", "compiled"] { #expect(!lines.contains { $0.contains(word) }, "\(word)") }
        }
    }
}

/// The Claude app refuses to go on in a project that is gone, but it can make a copy again. Nothing says what the others do.
@Test func onlyWhatIsSureIsSaidForSure() {
    #expect(Removal(.project, isOne: true, talks: [.claude: 3]).talks == ["3 Claude Code conversations took place in it. Without this folder, they can no longer be continued."])
    #expect(Removal(.project, isOne: true, talks: [.codex: 1, .claude: 1]).talks == ["1 Claude Code conversation took place in it. Without this folder, it can no longer be continued.", "1 Codex conversation took place in it. Without this folder, you may not be able to continue it."])
    #expect(Removal(.project, isOne: true, talks: [.codex: 1, .cursor: 1]).talks == ["1 Codex and 1 Grok Build conversations took place in it. Without this folder, you may not be able to continue them."])
    #expect(Removal(.copy, talks: [.claude: 3]).talks == ["3 Claude Code conversations took place in them. Without these folders, you may not be able to continue them."])
    #expect(Removal.conversation(.codex) == ["Its text goes: Codex can no longer show it or continue it.", "Nothing changes in your projects."])
}

@Test func aConversationCountsBelowItsFolderToo() {
    let talks = Talks([talk(.claude, "/a/shop"), talk(.claude, "/a/shop/src/app"), talk(.codex, "/a/shop"), talk(.codex, "/a/shop-2"), talk(.cursor, nil), talk(.claude, "/private/tmp/x")])
    #expect(Talks.count(talks.inside("/a/shop")) == [.claude: 2, .codex: 1] && Talks.count(talks.inside("/a/shop/src")) == [.claude: 1])
    #expect(talks.inside("/tmp/x").count == 1 && talks.inside("/b").isEmpty, "macOS writes this folder in two ways")
}

@Test func aDossierCountsTheConversations() throws {
    func copy(_ path: String, _ talks: [Tool: Int]) -> Leftover { Leftover(kind: .copy, path: path, name: "shop", root: path, bytes: 9, state: .unused, talks: talks) }
    let dossier = try #require(Dossier([copy("/1", [.claude: 2]), copy("/2", [.claude: 1, .codex: 1]), copy("/3", [:])]))
    #expect(dossier.talks == ["3 Claude Code and 1 Codex conversations took place in them. Without these folders, you may not be able to continue them."])
    let quiet = try #require(Dossier([copy("/3", [:])]))
    #expect(quiet.talks.isEmpty, "none took place there: not a word")
}

/// Started from the root of the disk, a program still runs from its folder, or with a library that is in it.
@Test func aProgramCountsWhereItComesFrom() throws {
    let files = FileManager.default, home = files.temporaryDirectory.resolvingSymlinksInPath().appending(path: "dustpaw-\(UUID())"), tool = home.appending(path: "shop/node_modules/tool"), lib = home.appending(path: "blog/node_modules/lib")
    defer { try? files.removeItem(at: home) }
    for folder in [tool, lib, home.appending(path: "bin")] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
    try Data("#include <dlfcn.h>\n#include <stdio.h>\n#include <unistd.h>\nint main(int n, char **a) { if (n > 1 && !dlopen(a[1], RTLD_NOW)) return 1; puts(\"ready\"); fflush(stdout); pause(); return 0; }\n".utf8).write(to: home.appending(path: "main.c"))
    try Data("int one(void) { return 1; }\n".utf8).write(to: home.appending(path: "lib.c"))
    func compile(_ arguments: String...) throws {
        let compiler = Process(); compiler.executableURL = URL(fileURLWithPath: "/usr/bin/cc"); compiler.arguments = arguments
        try compiler.run(); compiler.waitUntilExit()
        #expect(compiler.terminationStatus == 0)
    }
    let own = tool.appending(path: "tool"), other = home.appending(path: "bin/other"), library = lib.appending(path: "lib.dylib")
    try compile(home.appending(path: "main.c").path, "-o", own.path); try files.copyItem(at: own, to: other)
    try compile("-dynamiclib", home.appending(path: "lib.c").path, "-o", library.path)
    func start(_ program: URL, _ arguments: [String] = []) throws -> Process {
        let process = Process(), output = Pipe()
        (process.executableURL, process.arguments, process.standardOutput, process.currentDirectoryURL) = (program, arguments, output, URL(fileURLWithPath: "/"))
        try process.run()
        #expect(output.fileHandleForReading.availableData == Data("ready\n".utf8), "it runs, and its library is loaded")
        return process
    }
    let first = try start(own)
    defer { first.terminate() }
    let before = try #require(InUse.read())
    #expect(before.holds(home.appending(path: "shop").path) && !before.holds(home.appending(path: "blog").path))
    let second = try start(other, [library.path])
    defer { second.terminate() }
    let after = try #require(InUse.read())
    #expect(after.holds(home.appending(path: "blog").path))
}

/// The window is never smaller than 940 by 680. The menu takes 216 of it, the edges 16 and the cat 132.
@MainActor @Test func allOfItFitsTheSmallestWindow() throws {
    let home = URL(fileURLWithPath: "/Users/ada"), ai = AIModel(home: home, root: home, disk: { Disk(total: 1_000_000_000_000, free: 61_000_000_000) }), files = FilesModel(home: home, defaults: UserDefaults(suiteName: "removal-\(UUID())")!)
    let model = Model(file: FileManager.default.temporaryDirectory.appending(path: "dustpaw-\(UUID()).json"), mole: nil), trash = Trash(files: files, ai: ai)
    let talks = Dictionary(uniqueKeysWithValues: Tool.allCases.map { ($0, 120) })
    for kind in [Leftover.Kind.copy, .project, .build, .temporary] {
        for n in [1, 14] {
            let ones = (0..<n).map { index -> Leftover in
                let added = Date.now - Double(index * 40) * 86_400, path = "/Users/ada/dev/\(index)/configuration-\(index % 5).json"
                var one = Leftover(kind: kind, path: path, name: "a-long-project-name", root: "/\(index)", owner: .tool(.antigravity), bytes: 1_600_000_000, added: added, changed: .now - 200 * 86_400)
                (one.repos, one.state, one.stays, one.kept) = (["/x"], .unused, ["settings-\(index).local.json", ".env"], 9_000_000)
                if kind != .build { one.talks = talks }
                return one
            }
            let dossier = try #require(Dossier(ones)), page = DossierView(root: Block(id: "", name: "", parts: []), dossier: dossier) {}
            // Asked for its own height, it shows all of its text: only a smaller one makes it scroll.
            let view = NSHostingView(rootView: page.fixedSize(horizontal: false, vertical: true).environment(ai).environment(trash).environment(model).environment(\.colorScheme, .light).frame(width: 724).background(.white))
            #expect(view.fittingSize.height <= 532, "\(kind), \(n): \(view.fittingSize.height)")
        }
    }
    // The last word of Clean, with a line of each kind.
    let rows = [YourCall.rooms, YourCall.copies, YourCall.builds, YourCall.worktrees, YourCall.drafts].map { name -> Report.Row in
        let talks: [String: Int]? = name == YourCall.builds ? nil : [Tool.claude.rawValue: 12, Tool.codex.rawValue: 1]
        let files = (0..<14).map { Report.File(name: "a-long-project-name / fix-\($0)", bytes: 6e8, parts: ["/\($0)"], canGo: true, talks: talks) }
        return Report.Row(name: name, text: "", bytes: 9e9, files: files)
    }
    let report = Report(Run(action: .clean, isPreview: true), leftovers: Array(rows.prefix(3)), yours: Array(rows.suffix(2)))
    model.selection = Set(rows.flatMap(\.picks).filter { $0.file.hasSuffix("1") || $0.file.hasSuffix("2") })
    let last = NSHostingView(rootView: ConfirmView(report: report) {}.environment(model).environment(\.colorScheme, .light))
    #expect(last.fittingSize.height <= 640, "\(last.fittingSize.height)")
    // An open card shows 200 points of each half.
    for name in rows.map(\.name) {
        let about = try #require(Report.Row.abouts[name])
        for text in [about.why, about.after] { #expect((text as NSString).boundingRect(with: CGSize(width: 380, height: 900), options: .usesLineFragmentOrigin, attributes: [.font: NSFont.systemFont(ofSize: 12)]).height <= 150, "\(text)") }
    }
}
