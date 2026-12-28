import Foundation

/// Keeps this Mac awake for a while, as `caffeinate` does. The screen still turns off, and a closed lid still puts a laptop to sleep.
@MainActor @Observable
final class Awake {
    /// In hours.
    enum Span: Int, CaseIterable {
        case one = 1, two = 2, five = 5, always = 0
        var name: String { self == .always ? "∞" : "\(rawValue)h" }
        var words: String { self == .always ? "until you turn it off" : "for \(count(rawValue, "hour"))" }
    }
    /// What the menu bar shows of it.
    struct Face { var span: Span?, line = "Keep awake" }

    private(set) var span: Span?
    private var end: Date?
    /// After each change, with the battery when it is the one that stopped it.
    @ObservationIgnored var changed: (Vitals.Power?) -> Void = { _ in }
    @ObservationIgnored private var release: (() -> Void)?
    @ObservationIgnored private var work: Task<Void, Never>?
    private let hold: () -> () -> Void, power: () -> Vitals.Power?

    init(hold: @escaping () -> () -> Void = Awake.hold, power: @escaping () -> Vitals.Power? = { Vitals.power() }) {
        (self.hold, self.power) = (hold, power)
    }

    /// macOS lets go by itself when the app quits, or crashes. No permission, no other program.
    nonisolated private static func hold() -> () -> Void {
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Dustpaw keeps this Mac awake")
        return { ProcessInfo.processInfo.endActivity(activity) }
    }

    /// The same one again turns it off.
    func choose(_ new: Span, now: Date = .now) {
        guard new != span else { return stop() }
        if release == nil { release = hold() }
        (span, end) = (new, new == .always ? nil : now + Double(new.rawValue) * 3600)
        changed(nil)
        // Once a minute, for the battery. Nothing runs while it is off.
        work?.cancel()
        work = Task { [weak self] in
            while let pause = self?.pause, (try? await Task.sleep(for: .seconds(pause))) != nil { self?.check() }
        }
        check(now: now)
    }
    private var pause: Double? { span == nil ? nil : min(60, max(0, end?.timeIntervalSinceNow ?? 60)) }

    func check(now: Date = .now) {
        guard span != nil else { return }
        if let end, now >= end { return stop() }
        if let power = power(), power.isAlmostEmpty { stop(by: power) }
    }
    private func stop(by battery: Vitals.Power? = nil) {
        work?.cancel()
        release?()
        (span, end, release, work) = (nil, nil, nil, nil)
        changed(battery)
    }

    func face(now: Date = .now) -> Face {
        guard let span else { return Face() }
        return Face(span: span, line: end.map { hoursAndMinutes(Int(($0.timeIntervalSince(now) / 60).rounded(.up))) + " left" } ?? "Until turned off")
    }
}
