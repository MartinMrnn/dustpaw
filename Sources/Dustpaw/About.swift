import Foundation

extension Report.Row {
    /// Read once the card is open, before anything is ticked.
    struct About: Equatable { let why: String, after: String }

    /// What each half answers.
    static func titles(_ kind: Report.Kind) -> (why: String, after: String) { (kind == .yours ? "Why it’s your call" : "Why it can go", "What changes") }

    /// Nil when Dustpaw does not delete it, or has nothing more to say than the card.
    func about(_ kind: Report.Kind) -> About? {
        switch kind {
        case .safe, .notice: Self.abouts[name]
        // "Used in the last 7 days." has the name of what can go.
        case .leftovers, .yours: canGo ? Self.abouts[name] : nil
        default: nil
        }
    }

    static let abouts: [String: About] = [
        "Browser caches": About(why: "Copies of websites that your browser keeps to open them faster.", after: "Some pages load slower the first time. Bookmarks, tabs and passwords stay."),
        "App caches": About(why: "Temporary files that each app makes again on its own.", after: "An app may open slower the first time. Your documents and settings stay."),
        "macOS caches": About(why: "Temporary files that macOS makes again on its own.", after: "Some things may be slower the first time. Your files and settings stay."),
        "Logs and crash reports": About(why: "Notes that apps and macOS write about what they did.", after: "Nothing you can see. If an app crashed, the details that explain it are gone."),
        "Developer caches": About(why: "Packages and build files that your tools download or make again.", after: "Your next build takes longer, and may need the internet."),
        "Files in the Trash": About(why: "You already put them in the Trash.", after: "They are gone for good. Look inside first."),
        "Files of deleted apps": About(why: "The apps they belong to are no longer on this Mac.", after: "If you install one of them again, its old settings are gone."),
        "Recent items list": About(why: "Lists that macOS keeps of what you opened last.", after: "These lists and the saved windows start empty. The files themselves stay."),
        "Other files": About(why: "Mole knows these places, but Dustpaw can’t say more about them.", after: "Dustpaw can’t tell. Look at the files first."),

        YourCall.rooms: About(why: "An AI tool put its drafts there during a conversation. It is over, nothing changed for a day, and no app works in there.", after: "If you take up the conversation again, its drafts are gone. The conversation stays, and so does what it wrote in your projects."),
        YourCall.copies: About(why: "An AI tool worked in these copies of your projects, and the main branch already has all their changes. Git knows it from the files on this Mac: no account is needed.", after: "The projects stay, with all that work. So do the files that exist only in a copy, such as .env."),
        YourCall.builds: About(why: "Your tools made them from your projects, and nothing changed in those projects for 7 days.", after: "The next build takes longer, and may download packages again. Your code stays."),

        YourCall.drafts: About(why: "The conversations are over, but these folders hold projects saved nowhere else. They may be tests, or something you want to keep: only you know.", after: "Once the Trash is empty, that work is gone for good."),
        YourCall.worktrees: About(why: "An AI tool worked in these copies of your projects. Nothing proves that the main branch has all their changes.", after: "Changes that were never committed are lost. What is on a branch stays in the project."),
        "Docker data": About(why: "Dustpaw can’t tell which images, containers and volumes you still use.", after: "All of them go, with the databases inside. Images can be downloaded again."),
        "OrbStack data": About(why: "Dustpaw can’t tell which images, containers and volumes you still use.", after: "All of them go, with the databases inside. Images can be downloaded again."),
        "iPhone backups": About(why: "Dustpaw can’t tell whether you have another backup.", after: "Without another one, such as iCloud, you can’t bring back what was on that phone."),
        "Xcode archives": About(why: "Each one is a version of your app, ready to release. Dustpaw can’t tell which ones still matter.", after: "The crash reports of those versions become hard to read."),
        "Xcode builds": About(why: "Xcode made them from your projects.", after: "The next build takes longer. Your code stays."),
        "iPhone simulators": About(why: "Dustpaw can’t tell which ones you still test on.", after: "Your test apps and their data are gone. You can add new simulators in Xcode."),
        YourCall.installer: About(why: "It only serves to install macOS again, here or on another Mac.", after: "You can download it again from Apple."),
        "LM Studio models": About(why: "Dustpaw can’t tell which ones you still use.", after: "LM Studio needs to download them again, which can be slow."),
        "pnpm packages": About(why: "Several projects share them, so Dustpaw can’t tell what is still needed.", after: "Your next install downloads them again."),
    ]
}
