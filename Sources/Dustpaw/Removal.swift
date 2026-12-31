import Foundation

/// What a removal does, in plain words, one idea per line. The pages, the questions and the cards of Clean all take their sentences here.
struct Removal {
    /// Why it can go.
    let why: [String]
    /// What leaves, and how to have it again.
    let goes: [String]
    /// What does not change.
    let stays: [String]
    /// What becomes of the conversations that took place in it.
    let talks: [String]

    /// `project` is the one the copies come from, nil for several. Without a known `site`, the work is still somewhere else. Of build files, `isOne` is about their project.
    init(_ kind: Leftover.Kind, isOne: Bool = false, project: String? = nil, site: String? = nil, hasRepos: Bool = false, talks: [Tool: Int] = [:]) {
        let it = isOne ? "it" : "them", quiet = "No app is working in \(it), and no conversation has for 30 days."
        let text = talks.isEmpty ? [] : ["The text of the \(talks.values.reduce(0, +) == 1 ? "conversation" : "conversations") stays on this Mac."]
        switch kind {
        case .copy:
            why = ["All the work in \(it) is already in the main version of \(project ?? "your projects")\(site.map { ", on \($0)" } ?? "").", quiet]
            goes = ["The \(isOne ? "copy goes" : "copies go"), build files included.", "An AI tool makes a new one when it needs it."]
            stays = ["Nothing changes in \(project ?? "your projects")."] + text
        case .project:
            why = [site.map { "All its work is on \($0), in its main version." } ?? "All its work is also saved in another place, in its main version.", "Nothing changed in it for 6 months.", quiet]
            goes = ["The whole project goes, build files included.", "To \(site.map { "work on it again, download it from \($0)" } ?? "have it back, copy it from that other place")."]
            stays = ["The project stays \(site.map { "on \($0)" } ?? "in that other place")."] + text
        case .build:
            why = ["They hold what your tools downloaded or made, not your work.", "No app is working in \(isOne ? "this project" : "these projects")."]
            goes = ["Your tools download or make them again at the next install or build.", "Until then, \(isOne ? "the" : "a") project may not start."]
            stays = ["Your code and your conversations don’t change."]
        case .temporary:
            why = ["No conversation and no app is using \(it) now."] + (hasRepos ? ["The work of the projects in \(it) is already in their main version."] : [])
            goes = ["Drafts that an AI tool made for itself.", "Nothing makes them again."]
            stays = ["Nothing changes in your \(hasRepos ? "other " : "")projects.", "Your conversations stay, without these drafts."]
        }
        self.talks = Self.talks(talks, kind, isOne: isOne)
    }

    /// The Claude app refuses to go on in a project that is gone. It can make a copy of its own again, as long as its branch is there. Nothing says what the other tools do.
    static func talks(_ talks: [Tool: Int], _ kind: Leftover.Kind, isOne: Bool) -> [String] {
        let known = Tool.allCases.filter { talks[$0, default: 0] > 0 }, sure = kind == .project ? known.filter { $0 == .claude } : []
        return [(sure, true), (known.filter { !sure.contains($0) }, false)].filter { !$0.0.isEmpty }.map { tools, isSure in
            let n = tools.reduce(0) { $0 + talks[$1, default: 0] }, names = tools.map { "\(talks[$0, default: 0].formatted(.number.locale(english))) \($0.rawValue)" }.formatted(.list(type: .and).locale(english))
            let end = isSure ? "\(n == 1 ? "it" : "they") can no longer be continued" : "you may not be able to continue \(n == 1 ? "it" : "them")"
            return "\(names) conversation\(n == 1 ? "" : "s") took place in \(isOne ? "it" : "them"). Without \(isOne ? "this folder" : "these folders"), \(end)."
        }
    }
    /// Before anyone counted them.
    static let anyTalks = "You may not be able to continue the conversations that took place in them."
    static func conversation(_ tool: Tool) -> [String] { ["Its text goes: \(tool.rawValue) can no longer show it or continue it.", "Nothing changes in your projects."] }
    static let back = "You can put it all back until you empty the Trash."
}
