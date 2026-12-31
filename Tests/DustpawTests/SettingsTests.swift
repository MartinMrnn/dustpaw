import AppKit
import SwiftUI
import Testing
@testable import Dustpaw

/// A Mole that says a new figure every 20 ms, or scans, while its file `on` is there. It counts how many times it was started.
private struct FakeMole {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    var file: URL { folder.appending(path: "mo") }
    var on: URL { folder.appending(path: "on") }
    var starts: Int { ((try? String(contentsOf: folder.appending(path: "starts"), encoding: .utf8)) ?? "").count }
    /// The last figure it said: it stands still once Mole is gone.
    var last: String? { try? String(contentsOf: folder.appending(path: "last"), encoding: .utf8) }

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let line = #"{"hardware":{"model":"Mac mini","cpu_model":"Apple M4"},"health_score":90,"cpu":{"usage":%d,"load1":1.2,"logical_cpu":10},"memory":{"used":1,"total":2,"used_percent":50,"swap_used":0,"pressure":"normal"},"disks":[{"used":1,"total":2,"used_percent":50,"external":false}]}"#
        try """
        #!/bin/bash
        cd "\(folder.path)"
        case "$1" in
          status) printf x >> starts; n=$(( $(wc -c < starts) * 1000 ))
            while [ -e on ]; do n=$((n + 1)); printf '\(line)\\n' $n; echo $n > last; sleep 0.02; done;;
          clean) while [ -e on ]; do sleep 0.1; done;;
        esac
        """.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        try Data().write(to: on)
    }
    /// `slowness`: how long this Mac takes to add its own sensors to each figure.
    @MainActor func model(patience: Duration, slowness: Double = 0) throws -> Model {
        try Model(file: folder.appending(path: "reports.json"), defaults: #require(UserDefaults(suiteName: "test-\(UUID())")), mole: file.path, patience: patience, sensors: { _ in Thread.sleep(forTimeInterval: slowness); return .init() })
    }
}
@MainActor private func wait(_ isDone: () -> Bool) async throws {
    for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
    #expect(isDone())
}

/// Nobody sees the figures: Mole stops reading them. They come back on their own, over the last ones. On a slow Mac, some were still on their way.
@MainActor @Test(arguments: [0, 0.1]) func moleRestsWhenNobodyLooks(slowness: Double) async throws {
    let mole = try FakeMole(), model = try mole.model(patience: .milliseconds(100), slowness: slowness)
    defer { try? FileManager.default.removeItem(at: mole.folder) }
    model.listen()
    try await wait { model.cpu.count > 3 }
    model.isOutOfSight = true
    // On a busy Mac, two equal figures in a row are not a proof.
    var last: String?, tries = 0
    repeat { (last, tries) = (mole.last, tries + 1); try await Task.sleep(for: .milliseconds(300)) } while mole.last != last && tries < 30
    #expect(mole.last == last && mole.starts == 1, "Mole is gone")

    model.isOutOfSight = false
    #expect(model.snapshot != nil && model.isComplete, "the last figures stay until the next ones")
    try await wait { (model.cpu.last ?? 0) > 2000 }
    #expect(mole.starts == 2)
    #expect(model.cpu.allSatisfy { $0 > 2000 }, "a graph has no hour: what is older than it says is gone")
    model.isOutOfSight = true
}

/// From one app to the next and back: nothing is missing from the graphs.
@MainActor @Test func aShortAbsenceLeavesNoGap() async throws {
    let mole = try FakeMole(), model = try mole.model(patience: .milliseconds(400))
    defer { try? FileManager.default.removeItem(at: mole.folder) }
    model.listen()
    try await wait { model.cpu.count > 3 }
    model.isOutOfSight = true
    try await Task.sleep(for: .milliseconds(100))
    model.isOutOfSight = false
    try await Task.sleep(for: .milliseconds(600))
    #expect(mole.starts == 1)
    #expect(zip(model.cpu, model.cpu.dropFirst()).allSatisfy { $1 == $0 + 1 })
    model.isOutOfSight = true
    try await Task.sleep(for: .milliseconds(600))
}

/// Only the live figures rest.
@MainActor @Test func aScanGoesOnOutOfSight() async throws {
    let mole = try FakeMole(), model = try mole.model(patience: .milliseconds(50))
    defer { try? FileManager.default.removeItem(at: mole.folder) }
    model.listen()
    model.preview(.clean)
    try await wait { model.cpu.count > 1 }
    model.isOutOfSight = true
    try await Task.sleep(for: .milliseconds(300))
    #expect(model.isRunning && model.failure == nil)
    model.cancel()
}

@MainActor @Test func theMenuLeavesWithThePage() async throws {
    let mole = try FakeMole(), model = try mole.model(patience: .seconds(1))
    defer { try? FileManager.default.removeItem(at: mole.folder) }
    model.isMenuOpen = true
    model.go(.files)
    #expect(!model.isMenuOpen)
    model.isMenuOpen = true
    model.isEditing = true
    #expect(!model.isMenuOpen, "its button is gone too")
}

@MainActor @Test func theWidgetsOfTheMenuBarTakeThePlaceOfThePage() async throws {
    let mole = try FakeMole(), model = try mole.model(patience: .seconds(1))
    defer { try? FileManager.default.removeItem(at: mole.folder) }
    model.isMenuOpen = true
    model.isArranging = true
    #expect(!model.isMenuOpen && model.hasTop)
    model.isEditing = true
    #expect(!model.isArranging, "one board at a time")
    model.isArranging = true
    #expect(!model.isEditing)
    // Also from the page that is already open.
    model.go(model.page)
    #expect(!model.isArranging && !model.hasTop)
}

@MainActor @Test func theButtonOfTheTourStandsOutAtFirstOnly() throws {
    let mole = try FakeMole(), ignored = try mole.model(patience: .seconds(1)), opened = try mole.model(patience: .seconds(1))
    defer { try? FileManager.default.removeItem(at: mole.folder) }
    #expect((0..<7).map { _ in ignored.callForTour(); return ignored.isTourCalling } == [true, true, true, true, true, false, false])
    opened.callForTour()
    #expect(opened.isTourCalling)
    opened.endTourCall()
    #expect(!opened.isTourCalling)
    opened.callForTour()
    #expect(!opened.isTourCalling, "seen once, it is a button like the others")
    #expect(!opened.isTourSeen, "closed before the end, it starts again")
    opened.isTourSeen = true
    #expect(opened.isTourSeen)
}

@MainActor @Test func theTourLeavesWhenSomethingElseOpens() async throws {
    let mole = try FakeMole(), model = try mole.model(patience: .seconds(1)), button = CGPoint(x: 700, y: 60)
    defer { try? FileManager.default.removeItem(at: mole.folder) }
    model.tour = button
    #expect(model.isCovered && model.hasTop, "Escape closes the tour, not what is under it")
    model.isMenuOpen = true
    #expect(model.tour == nil && model.isMenuOpen)
    model.isMenuOpen = false
    model.tour = button
    model.isEditing = true
    #expect(model.tour == nil)
    model.isEditing = false
    model.tour = button
    model.go(model.page)
    #expect(model.tour == nil && !model.isCovered)
}

/// The small pictures show both looks, whatever the one of the window.
@MainActor @Test func aPictureHasItsOwnLook() {
    var light = EnvironmentValues(), dark = EnvironmentValues()
    (light.colorScheme, dark.colorScheme) = (.light, .dark)
    #expect(Theme.background.resolve(in: light) == Color(hex: 0xFFFFFF).resolve(in: light))
    #expect(Theme.background.resolve(in: dark) == Color(hex: 0x1E1F21).resolve(in: dark))
}

/// Mole stops on its own, with figures on screen: Overview still offers to start them again.
@MainActor @Test func theFiguresCanStartAgain() async throws {
    let mole = try FakeMole(), model = try mole.model(patience: .seconds(60))
    defer { try? FileManager.default.removeItem(at: mole.folder) }
    model.listen()
    try await wait { model.cpu.count > 3 }
    #expect(model.lead == .checkup)
    try FileManager.default.removeItem(at: mole.on)
    try await wait { model.streamError != nil }
    #expect(model.hasFigures && model.lead == .restart)
    try Data().write(to: mole.on)
    model.listen()
    try await wait { (model.cpu.last ?? 0) > 2000 }
    #expect(mole.starts == 2 && model.lead == .checkup)
    // What Mole does goes first.
    model.preview(.clean)
    #expect(model.lead == .progress(.clean))
    model.cancel()
}

/// Escape also stops Mole, or leaves a report: never while the settings, or the widgets of the menu bar, are on top.
@MainActor @Test func escapeClosesTheMenuFirst() async throws {
    let mole = try FakeMole(), model = try mole.model(patience: .seconds(1)), defaults = try #require(UserDefaults(suiteName: "test-\(UUID())"))
    defer { try? FileManager.default.removeItem(at: mole.folder) }
    // Without the cat: it needs a graphics processor, and the Macs of GitHub have none.
    let view = ZStack { NextStep(isConfirming: .constant(false)); SettingsMenu() }
        .environment(model).environment(Keeper(app: mole.folder, folder: mole.folder) { _ in true }).environment(OwnUpdate(defaults: defaults, isBusy: { false })).defaultAppStorage(defaults)
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 600), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: view)
    func escape() async throws {
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(20))
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)
        _ = try window.performKeyEquivalent(with: #require(key))
    }
    // Pressed again and again: a slow Mac draws late, and what is gone from the model can still take the key.
    model.preview(.clean)
    model.isArranging = true
    for _ in 0..<15 { try await escape() }
    #expect(model.isArranging && model.isRunning)
    model.isArranging = false
    model.isMenuOpen = true
    for _ in 0..<500 where model.isMenuOpen { try await escape() }
    #expect(!model.isMenuOpen && model.isRunning)
    for _ in 0..<500 where model.isRunning { try await escape() }
    #expect(!model.isRunning)
}
