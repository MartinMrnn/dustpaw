import SwiftUI

/// The middle of the page, for a page of this size: the cat, and the ring around it, or the sliders under it.
struct Stage: Equatable {
    let size: CGSize
    /// Optimize has them, and no ring.
    var hasSliders = false

    /// 1 is a cat 330 points tall. The usual window gives 1.08, the smallest one 0.94.
    var scale: Double { min(1.3, 0.94 + max(0, size.height - 664) * 0.00156) }
    /// Smaller above the sliders: it needs room around it.
    var catHeight: Double { (hasSliders ? 212 : 330) * scale }
    var cat: CGPoint {
        // What stands on the words: with the sliders, the cat, a gap and the deck.
        let stack = hasSliders ? 441 * scale + 130 : 363 * scale + 130
        return CGPoint(x: size.width / 2, y: catHeight / 2 + max(0, Double(size.height) - stack) * 0.4)
    }
    var deck: CGRect { let width = min(Double(size.width) - 64, 800); return CGRect(x: (Double(size.width) - width) / 2, y: cat.y + catHeight / 2 + 28 * scale, width: width, height: 160 * scale) }
    /// From one slider to the next.
    var step: Double { (Double(deck.width) - 40) / Double(Report.order.count) }
    func slider(_ n: Int) -> CGPoint { CGPoint(x: Double(deck.minX) + 20 + (Double(n) + 0.5) * step, y: Double(deck.midY)) }
    /// Where a file goes when the cat eats it.
    var mouth: CGPoint { CGPoint(x: cat.x, y: cat.y + 30 * scale) }
    var bin: CGPoint { CGPoint(x: size.width - 62, y: size.height - 60) }

    /// A quarter turn is right in front of the cat.
    func point(_ angle: Double) -> CGPoint {
        let x = min(313 * scale, size.width * 0.4) * cos(angle), y = 74 * scale * sin(angle), tilt = -0.09
        return CGPoint(x: cat.x + x * cos(tilt) - y * sin(tilt), y: cat.y + 58 * scale + x * sin(tilt) + y * cos(tilt))
    }
}

/// What turns around the cat: a file Mole found, or a part of the Mac it will look at.
struct Thing: Identifiable, Equatable {
    let id: String
    let name: String
    var bytes = 0.0
    /// The names a logo is looked for under.
    var parts: [String] = []
    var icon = Icon.package
    var isFile = true
    var size: Double { isFile ? min(74, max(32, 30 + (bytes / 8.6e9).squareRoot() * 44)) : 42 }
}

/// Where each thing is at a given time. Nothing is drawn here, and nothing ticks: the same date always gives the same places.
struct Orbit {
    enum Way: Equatable { case eaten, binned, card(String), gone }
    struct Item: Identifiable {
        var thing: Thing
        var slot: Glide
        let born: Date
        /// Where it comes from; nil when it was there all along.
        let from: CGPoint?
        var exit: (way: Way, since: Date)?
        var id: String { thing.id }
    }
    /// `ink` is how strong the drawing is: paler behind the cat, on a paper that stays opaque.
    struct Spot { var point: CGPoint; var scale: Double; var opacity = 1.0; var ink = 1.0; var turn = 0.0; var isFront: Bool; var isNamed = false }

    /// In their order around the ring, then the ones on their way out.
    private(set) var items: [Item] = []
    private var spin = (angle: 0.0, speed: 0.0, since: Date.distantPast)
    static let front = Double.pi / 2, most = 12, meal = 0.56, flight = 0.62
    private static let arrival = Spring(duration: 0.9, bounce: 0.08)

    /// From one value to another, and able to change its mind on the way without a jolt.
    struct Glide {
        private(set) var from: Double, to: Double, speed = 0.0, since: Date
        private static let spring = Spring(duration: 0.8, bounce: 0)
        init(_ value: Double) { from = value; to = value; since = .distantPast }
        func at(_ date: Date) -> Double { Self.spring.value(fromValue: from, toValue: to, initialVelocity: speed, time: min(9, date.timeIntervalSince(since))) }
        mutating func go(to new: Double, at date: Date) {
            guard abs(new - to) > 1e-6 else { return }
            let speed = Self.spring.velocity(fromValue: from, toValue: to, initialVelocity: speed, time: min(9, date.timeIntervalSince(since)))
            (from, to, self.speed, since) = (at(date), new, speed, date)
        }
    }

    var isEmpty: Bool { items.isEmpty }
    var isResting: Bool { spin.speed == 0 }
    /// Forgets the ones that are out.
    mutating func sweep(at date: Date) { items.removeAll { Self.isOver($0, at: date) } }
    private var staying: [Item] { items.filter { $0.exit == nil } }
    func turned(_ date: Date) -> Double { spin.angle + (spin.speed == 0 ? 0 : spin.speed * date.timeIntervalSince(spin.since)) }
    mutating func turn(at speed: Double, from date: Date) { spin = (turned(date), speed, date) }

    /// The heaviest ones: more would hide each other.
    static func heaviest(_ things: [Thing]) -> [Thing] {
        guard things.count > most else { return things }
        let kept = Set(things.sorted { $0.bytes > $1.bytes }.prefix(most).map(\.id))
        return things.filter { kept.contains($0.id) }
    }

    /// Follows the list. A new one lands in front, the others make room without passing each other.
    mutating func show(_ things: [Thing], at date: Date, from start: (Thing) -> CGPoint?, exit: (Thing) -> Way) {
        sweep(at: date)
        let wanted = Dictionary(things.map { ($0.id, $0) }) { $1 }
        var leaving = 0
        for i in items.indices where items[i].exit == nil {
            if let thing = wanted[items[i].id] { items[i].thing = thing } else {
                let way = exit(items[i].thing)
                items[i].exit = (way, date.addingTimeInterval(Double(leaving) * (way == .eaten ? 0.17 : 0.045))); leaving += 1
            }
        }
        var ring = staying, out = items.filter { $0.exit != nil }
        let known = Set(ring.map(\.id)), new = things.filter { !known.contains($0.id) }
        // The same one may come back while it leaves.
        out.removeAll { item in new.contains { $0.id == item.id } }
        for (n, thing) in new.enumerated() {
            let turned = turned(date)
            /// How far behind the front, going round.
            func behind(_ item: Item) -> Double { let a = (Self.front - item.slot.to - turned).truncatingRemainder(dividingBy: 2 * .pi); return a < 0 ? a + 2 * .pi : a }
            let place = ring.isEmpty || new.count > 1 ? ring.count : (ring.indices.min { behind(ring[$0]) < behind(ring[$1]) } ?? 0) + 1
            let slot = new.count > 1 ? Self.front - turned + 2 * .pi * Double(n) / Double(new.count) : Self.front - turned
            ring.insert(Item(thing: thing, slot: Glide(slot), born: date.addingTimeInterval(new.count > 1 ? Double(n) * 0.03 : 0), from: start(thing)), at: place)
        }
        // Even places, counted from the newest or else from the first.
        if let base = ring.firstIndex(where: { $0.id == new.first?.id }) ?? ring.indices.first {
            let first = ring[base].slot.to, step = 2 * Double.pi / Double(ring.count)
            for k in ring.indices {
                let i = (base + k) % ring.count, goal = first + Double(k) * step
                // The short way round.
                let turns = ((ring[i].slot.at(date) - goal) / (2 * .pi)).rounded()
                ring[i].slot.go(to: goal + turns * 2 * .pi, at: date)
            }
        }
        items = ring + out
    }

    private static func length(_ way: Way) -> Double { switch way { case .eaten: meal; case .binned, .card: flight; case .gone: 0.22 } }
    private static func isOver(_ item: Item, at date: Date) -> Bool { item.exit.map { date.timeIntervalSince($0.since) >= length($0.way) } ?? false }
    /// When the last one is out.
    var end: Date? { items.compactMap { item in item.exit.map { $0.since.addingTimeInterval(Self.length($0.way)) } }.max() }
    /// When each one reaches the cat's mouth.
    var meals: [Date] { items.compactMap { $0.exit?.way == .eaten ? $0.exit!.since.addingTimeInterval(Self.meal) : nil } }

    /// Where an item is. `cards` are the places of the report's cards. Nil once it is out.
    func spot(_ item: Item, at date: Date, on stage: Stage, cards: [String: CGRect] = [:], isStill: Bool = false) -> Spot? {
        if isStill, item.exit != nil { return nil }
        guard let exit = item.exit, date >= exit.since else { return turning(item, at: date, on: stage, isStill: isStill) }
        let t = date.timeIntervalSince(exit.since) / Self.length(exit.way)
        guard t < 1 else { return nil }
        let start = turning(item, at: exit.since, on: stage, isStill: false)
        let ink = start.ink + (1 - start.ink) * min(1, t * 3)
        func arc(to end: CGPoint, by top: CGPoint, _ t: Double) -> CGPoint { let u = 1 - t; return CGPoint(x: u * u * start.point.x + 2 * u * t * top.x + t * t * end.x, y: u * u * start.point.y + 2 * u * t * top.y + t * t * end.y) }
        switch exit.way {
        case .eaten:
            let t = UnitCurve.bezier(startControlPoint: .init(x: 0.45, y: 0.05), endControlPoint: .init(x: 0.7, y: 1)).value(at: t), end = stage.mouth
            return Spot(point: arc(to: end, by: CGPoint(x: (start.point.x + end.x) / 2, y: min(start.point.y, end.y) - 150), t), scale: start.scale * (t < 0.5 ? 1 + 0.3 * sin(.pi * t) : 1.3 - 2.3 * (t - 0.5)), opacity: t > 0.94 ? 0 : 1, ink: ink, turn: t * (start.point.x < end.x ? 200 : -200), isFront: true)
        case .binned:
            let t = UnitCurve.easeInOut.value(at: t), end = stage.bin
            return Spot(point: arc(to: end, by: CGPoint(x: end.x - 60, y: min(start.point.y, end.y) - 130), t), scale: start.scale * (1 - 0.72 * t), opacity: t > 0.92 ? 0 : 1, ink: ink, turn: t * 40, isFront: true)
        case .card(let id):
            guard let card = cards[id] else { return Spot(point: start.point, scale: start.scale, opacity: 1 - t, ink: start.ink, isFront: start.isFront) }
            let t = UnitCurve.bezier(startControlPoint: .init(x: 0.45, y: 0), endControlPoint: .init(x: 0.2, y: 1)).value(at: t), end = CGPoint(x: card.minX + 28, y: card.minY + 26)
            return Spot(point: arc(to: end, by: CGPoint(x: (start.point.x + end.x) / 2, y: min(start.point.y, end.y) - 90), t), scale: start.scale + (0.42 - start.scale) * t, opacity: t < 0.8 ? 1 : 1 - (t - 0.8) * 4, ink: ink, isFront: true)
        case .gone:
            return Spot(point: start.point, scale: start.scale * (1 - 0.15 * t), opacity: 1 - t, ink: start.ink, isFront: start.isFront)
        }
    }

    private func turning(_ item: Item, at date: Date, on stage: Stage, isStill: Bool) -> Spot {
        // Without motion, everyone is at the place it would have reached.
        let angle = isStill ? item.slot.to + spin.angle : item.slot.at(date) + turned(date), depth = (sin(angle) + 1) / 2, place = stage.point(angle)
        var spot = Spot(point: place, scale: 0.6 + 0.48 * depth, ink: 0.5 + 0.5 * depth, isFront: depth >= 0.5, isNamed: depth > 0.62)
        let age = date.timeIntervalSince(item.born)
        guard !isStill, age < 2 else { return spot }
        guard age >= 0 else { spot.opacity = 0; return spot }
        let t = Self.arrival.value(target: 1.0, time: age)
        spot.opacity = min(1, age / 0.2)
        guard let from = item.from else { spot.scale *= 0.7 + 0.3 * t; return spot }
        spot.point = CGPoint(x: from.x + (place.x - from.x) * t, y: from.y + (place.y - from.y) * t)
        spot.scale = 0.5 + (spot.scale - 0.5) * t
        spot.ink = 1 + (spot.ink - 1) * min(1, t)
        // On its way in, it passes in front.
        if t < 0.9 { spot.isFront = true; spot.isNamed = false }
        return spot
    }
}
