import SwiftUI

/// When the small card opens: once the pointer has been still for a moment, then almost at once from one place to the next.
struct Patience {
    private(set) var aim: Aim?
    private(set) var isOpen = false
    private var closed = Date.distantPast

    /// Seconds to wait before the card opens. Nil when there is nothing to wait for.
    mutating func move(to new: Aim?, at now: Date) -> Double? {
        // Moving inside the same place changes nothing to an open card.
        if new == aim, isOpen || new == nil { return nil }
        if new != aim { close(at: now) }
        aim = new
        return new == nil ? nil : now.timeIntervalSince(closed) < 0.6 ? 0.1 : 0.5
    }
    mutating func open() { isOpen = aim != nil }
    mutating func close(at now: Date) { if isOpen { closed = now }; isOpen = false }
}

/// A pointer that hurries to the panel on the right goes over places nobody asks about. As in the submenus of macOS, they are passed over.
struct Dash {
    private var path: [(point: CGPoint, time: Double)] = []

    /// True on the way there. Anywhere else, or at the pace of someone who looks around, false.
    mutating func move(to point: CGPoint, at time: Double) -> Bool {
        path.removeAll { time - $0.time > 0.08 }
        path.append((point, time))
        let right = Double(point.x - path[0].point.x), aside = Double(abs(point.y - path[0].point.y)), lapse = time - path[0].time
        return lapse > 0 && right / lapse > 600 && right * 2 > aside
    }
}

/// A name, a size and a few words, next to what the pointer is on.
struct HoverCard: View {
    struct Fact: Equatable { let state: Block.State; let text: String }
    let name: String
    let size: String
    var about = ""
    var marks: Set<Owner> = []
    let facts: [Fact]
    static let width: CGFloat = 224

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                Spacer(minLength: 0)
                Text(size).font(.system(size: 13, weight: .semibold)).monospacedDigit().fixedSize()
            }
            if !about.isEmpty { Text(about).font(Theme.caption).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true).padding(.bottom, 3) }
            ForEach(facts, id: \.state) { fact in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Swatch(state: fact.state).alignmentGuide(.firstTextBaseline) { $0.height - 0.5 }
                    Text(fact.text).font(Theme.caption).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            OwnerMarks(marks: marks, size: 18)
        }
        .padding(.horizontal, 12).padding(.vertical, 10).frame(width: Self.width, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 11).fill(Theme.raised).shadow(color: Theme.shadow.opacity(0.16), radius: 14, y: 6) }
        .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(Theme.text.opacity(0.1), lineWidth: 0.5) }
        .accessibilityHidden(true)
    }
}

/// Beside a place, never over it: on the right when there is room, else on the left.
struct Beside: ViewModifier {
    let place: CGRect
    let room: CGSize
    func body(content: Content) -> some View {
        let isRight = place.maxX + 10 + HoverCard.width <= room.width
        content
            .alignmentGuide(.leading) { _ in -(isRight ? place.maxX + 10 : place.minX - 10 - HoverCard.width) }
            .alignmentGuide(.top) { card in -max(0, min(place.minY + 8, room.height - card.height)) }
            .frame(width: room.width, height: room.height, alignment: .topLeading)
            .allowsHitTesting(false)
    }
}
