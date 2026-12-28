import Accessibility
import AppKit
import Observation

/// The new versions of Dustpaw itself: one question to GitHub a day, then the installer that put it there the first time.
@MainActor @Observable
final class OwnUpdate {
    /// `opening`: the new one is there, and takes over.
    enum State { case still, looking, installing, opening }
    private enum Source { case homebrew(URL), script }

    private(set) var state = State.still
    /// Why the last click changed nothing.
    private(set) var failure: String?
    /// The last answer of GitHub.
    private(set) var newest: Newest?
    /// Nil for a program without its app, as in the tests.
    let version: String?

    private let app: URL, source: Source?, starter: Starter, defaults: UserDefaults, least: Duration
    private let ask: Updates.Ask, isBusy: () -> Bool, open: (URL) async -> Bool
    @ObservationIgnored private var isLeaving = false

    private static let site = "MartinMrnn/dustpaw"
    /// The same line as in the README.
    private static let script = "set -o pipefail; /usr/bin/curl --proto =https -fsSL https://raw.githubusercontent.com/\(site)/main/install.sh | /bin/bash"

    /// `least`: how long a look lasts at least, or nobody would see it. `isBusy`: something else is at work, that a new version would cut.
    init(app: URL = Bundle.main.bundleURL, version: String? = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, starter: Starter = Starter(home: FileManager.default.homeDirectoryForCurrentUser, root: URL(fileURLWithPath: "/")),
         defaults: UserDefaults = .standard, least: Duration = .seconds(1.8), ask: @escaping Updates.Ask = Updates.online, isBusy: @escaping () -> Bool, open: @escaping (URL) async -> Bool = OwnUpdate.reopen) {
        (self.version, self.starter, self.defaults, self.least, self.ask, self.isBusy, self.open) = (version, starter, defaults, least, ask, isBusy, open)
        let real = app.resolvingSymlinksInPath(), kept = starter.home.appending(path: "Applications/Dustpaw.app")
        if let cellar = real.path.range(of: "/Cellar/dustpaw/"), let brew = starter.find("brew", for: real) {
            // Homebrew has a folder for each version, and a link that stays.
            (source, self.app) = (.homebrew(brew), URL(fileURLWithPath: String(real.path[..<cellar.lowerBound])).appending(path: "opt/dustpaw/Dustpaw.app"))
        } else { (source, self.app) = (real.path == kept.resolvingSymlinksInPath().path ? .script : nil, kept) }
        newest = defaults.data(forKey: "ownNewest").flatMap { try? JSONDecoder().decode(Newest.self, from: $0) }
    }

    /// Only when there is one.
    var next: String? { newest?.version.flatMap { new in version.flatMap { Newest.isNewer(new, than: $0) ? new : nil } } }
    var news: URL? { next.flatMap { URL(string: "https://github.com/\(Self.site)/releases/tag/v\($0)") } }
    /// A build of one's own, or the one of an administrator, is theirs to replace.
    var canInstall: Bool { source != nil }
    /// Homebrew builds it on this Mac.
    var isBuilt: Bool { if case .homebrew = source { true } else { false } }
    var isFree: Bool { !isBusy() }
    /// Nothing else can start meanwhile.
    var isInstalling: Bool { state == .installing || state == .opening }

    // MARK: looking

    func lookOnceADay(_ now: Date = .now) async {
        if let last = defaults.object(forKey: "ownAsked") as? Date, abs(now.timeIntervalSince(last)) < 86400 { return }
        await look(now, isAsked: false)
    }

    func look(_ now: Date = .now, isAsked: Bool = true) async {
        guard state == .still else { return }
        defaults.set(now, forKey: "ownAsked")
        (state, failure) = (.looking, nil)
        let start = ContinuousClock.now
        var found: String?
        do { found = try await ask(URL(string: "https://api.github.com/repos/\(Self.site)/releases/latest")!).flatMap(Self.version) }
        // Nothing was asked.
        catch let error as URLError where error.code == .notConnectedToInternet { defaults.removeObject(forKey: "ownAsked") } catch {}
        if isAsked { try? await Task.sleep(until: start + least) }
        state = .still
        if let found {
            newest = Newest(version: found, date: now)
            defaults.set(try? JSONEncoder().encode(newest), forKey: "ownNewest")
        } else if isAsked { failure = "No answer from GitHub" }
        if isAsked { AccessibilityNotification.Announcement(failure ?? next.map { "Dustpaw \($0) is out" } ?? "Up to date").post() }
    }

    /// Three numbers, and nothing else of the answer.
    private nonisolated static func version(in answer: Data) -> String? {
        let tag = ((try? JSONSerialization.jsonObject(with: answer)) as? [String: Any])?["tag_name"] as? String
        return tag?.wholeMatch(of: /v([0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6})/).map { String($0.1) }
    }

    // MARK: installing

    func install() async {
        guard let next, let source, state == .still, isFree else { return }
        (state, failure, isLeaving) = (.installing, nil, false)
        var last: (said: [String], code: Int32?)
        switch source {
        case .homebrew(let brew):
            last = await starter.run(brew, ["update", "--quiet"])
            if last.code == 0 { last = await starter.run(brew, ["upgrade", "--formula", "dustpaw"]) }
        case .script: last = await starter.run(starter.root.appending(path: "bin/bash"), ["-c", Self.script])
        }
        // Read from the disk: what an installer says is not a proof.
        let now = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
        state = .still
        guard last.code == 0 else { return failure = Installers.reason(last.said) ?? "The installer stopped with code \(last.code ?? -1)." }
        guard let now, !Newest.isNewer(next, than: now) else { return failure = "The installer says it is done, but it is still version \(now ?? version ?? "")." }
        guard !isLeaving else { return }
        state = .opening
        if await open(app) { return }
        (state, failure) = (.still, "Installed. Quit Dustpaw and open it again.")
    }
    /// Someone quits: the installation ends first, or half an app would be left. Then nothing opens again.
    func leave() { isLeaving = true }

    static func reopen(_ app: URL) async -> Bool {
        let settings = NSWorkspace.OpenConfiguration()
        settings.createsNewApplicationInstance = true
        guard (try? await NSWorkspace.shared.openApplication(at: app, configuration: settings)) != nil else { return false }
        NSApp.terminate(nil)
        return true
    }
}
