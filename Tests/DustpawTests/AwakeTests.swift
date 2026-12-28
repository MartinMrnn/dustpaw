import AppKit
import Testing
@testable import Dustpaw

/// Counts the holds. No test keeps a real Mac awake.
@MainActor private final class Bed {
    var held = 0, released = 0, power: Vitals.Power?, told: [Double?] = []
    lazy var awake: Awake = {
        let awake = Awake(hold: { self.held += 1; return { self.released += 1 } }, power: { self.power })
        awake.changed = { self.told.append($0?.percent) }
        return awake
    }()
    var isHeld: Bool { held - released == 1 }
    func charge(_ percent: Double, isPlugged: Bool = false) { power = .init(percent: percent, isPlugged: isPlugged, isCharging: isPlugged, minutes: nil) }
}
private let noon = Date(timeIntervalSince1970: 1_800_000_000)

@MainActor @Test func oneClickKeepsItAwakeAndTheSameOneLetsGo() {
    let bed = Bed(), awake = bed.awake
    #expect(awake.face(now: noon).line == "Keep awake" && bed.held == 0, "nothing without a click")
    awake.choose(.two, now: noon)
    #expect(bed.isHeld && awake.span == .two && awake.face(now: noon).line == "2h 0m left")
    #expect(awake.face(now: noon + 119).line == "1h 59m left" && awake.face(now: noon + 7190).line == "1m left")
    awake.choose(.five, now: noon + 60)
    #expect(bed.held == 1 && bed.isHeld && awake.face(now: noon + 60).line == "5h 0m left", "another time, and never two holds")
    awake.choose(.five, now: noon + 120)
    #expect(bed.released == 1 && awake.span == nil && awake.face(now: noon + 120).line == "Keep awake")
    #expect(bed.told == [nil, nil, nil], "turned off by hand: nothing to say")
}

@MainActor @Test func itEndsOnTimeOrNever() {
    let bed = Bed(), awake = bed.awake
    awake.choose(.one, now: noon)
    awake.check(now: noon + 3599); #expect(bed.isHeld)
    // With the lid closed, nothing was checked in between.
    awake.check(now: noon + 9000); #expect(bed.released == 1 && awake.span == nil)
    awake.choose(.always, now: noon)
    awake.check(now: noon + 864_000); #expect(bed.isHeld && awake.face(now: noon).line == "Until turned off")
}

@MainActor @Test func aLowBatteryStopsItAndSaysSo() {
    let bed = Bed(), awake = bed.awake
    bed.charge(11); awake.choose(.always, now: noon); #expect(bed.isHeld)
    bed.charge(5, isPlugged: true); awake.check(now: noon); #expect(bed.isHeld, "on power")
    bed.charge(10); awake.check(now: noon)
    #expect(!bed.isHeld && awake.span == nil && bed.told == [nil, 10])
    awake.choose(.one, now: noon)
    #expect(!bed.isHeld && awake.span == nil, "still too low")
    bed.power = nil; awake.choose(.one, now: noon); awake.check(now: noon)
    #expect(bed.isHeld, "a Mac without a battery")
}

@MainActor @Test func nobodyHasToLookForItToEnd() async throws {
    let bed = Bed()
    bed.awake.choose(.one, now: Date(timeIntervalSinceNow: -3599.8))
    #expect(bed.isHeld)
    for _ in 0..<100 where bed.isHeld { try await Task.sleep(for: .milliseconds(50)) }
    #expect(!bed.isHeld && bed.awake.span == nil)
}

@MainActor @Test func theCatOpensItsEyes() {
    let calm = CatHead.image(width: 19), awake = CatHead.image(width: 19, isAwake: true)
    #expect(awake.isTemplate && awake.size == calm.size, "the other icons do not move")
    #expect(awake.tiffRepresentation != calm.tiffRepresentation)
}
