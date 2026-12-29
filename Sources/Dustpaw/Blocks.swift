import Foundation

/// A group of things and what it weighs, down to the things themselves. A page of blocks is one tree of these.
struct Block: Identifiable, Equatable, Sendable {
    /// Blue, hatched and grey, from top to bottom. For personal things, "unused" stands for a fact: not opened for 6 months.
    enum State: Int, CaseIterable, Sendable { case unused, unknown, inUse }

    /// Its own among the blocks next to it.
    let id: String
    let name: String
    var icon: Icon?
    /// Under the name.
    var line = ""
    /// What it is, in a sentence, when its name is not enough.
    var about = ""
    /// What it is made of: "file", "app".
    var noun = "file"
    /// Who put it there. Their logos are under its name.
    var marks: Set<Owner> = []
    /// On a page cut by owner, a logo stands for the icon.
    var owner: Owner?
    /// A fact is told about it, never a verdict: "not opened for 6 months".
    var isPersonal = false
    /// How many have a newer version.
    var updates = 0
    /// Not read yet: it keeps its place on the page, and nothing is said of it.
    var isComing = false
    /// Another page lists what is in it: the way there. Nothing of it opens here.
    var door: Model.Place?
    /// Whether a click leads somewhere: not while it is read, nor once it turned out to be empty.
    var opens: Bool { !isComing && count > 0 }
    /// Its parts go in squares.
    var grid: Grid?
    private(set) var sizes: [State: Int] = [:]
    private(set) var counts: [State: Int] = [:]
    /// Biggest first. None in a block that opens on a list.
    private(set) var parts: [Block] = []
    /// What the list shows, biggest first.
    private(set) var things: [String] = []

    /// One thing, with its name and its hour.
    struct Line: Identifiable, Equatable, Sendable { let id: String, name: String, place: String, date: Date, bytes: Int, state: State }
    /// The biggest ones it holds, on the parts of a day.
    var lines: [Line] = []
    /// A day tells what came: a drawing of its types would not say it.
    var isStory: Bool { parts.first?.lines.isEmpty == false }

    var bytes: Int { sizes.values.reduce(0, +) }
    var count: Int { counts.values.reduce(0, +) }

    /// A block that opens on a list.
    init(id: String, name: String, icon: Icon? = nil, noun: String = "file", line: String? = nil, things: [(id: String, bytes: Int, state: State)]) {
        (self.id, self.name, self.icon, self.noun) = (id, name, icon, noun)
        for thing in things { sizes[thing.state, default: 0] += thing.bytes; counts[thing.state, default: 0] += 1 }
        self.things = things.sorted { ($0.bytes, $1.id) > ($1.bytes, $0.id) }.map(\.id)
        self.line = line ?? "\(Dustpaw.count(things.count, noun))."
    }
    /// A block that opens on others. An empty one is left out, once it is read.
    init(id: String, name: String, icon: Icon? = nil, noun: String = "file", line: String? = nil, parts: [Block]) {
        (self.id, self.name, self.icon, self.noun) = (id, name, icon, noun)
        self.parts = parts.filter { $0.count > 0 || $0.isComing }
        updates = self.parts.reduce(0) { $0 + $1.updates }
        for part in self.parts { sizes.merge(part.sizes, uniquingKeysWith: +); counts.merge(part.counts, uniquingKeysWith: +); marks.formUnion(part.marks.union([part.owner].compactMap { $0 })) }
        self.line = line ?? "\(Dustpaw.count(count, noun))."
    }

    /// A year or a month: where each part goes, and the squares with nothing.
    struct Grid: Equatable, Sendable {
        struct Cell: Equatable, Sendable { let id: String; let name: String }
        let columns: Int
        /// Over each column.
        var heads: [String] = []
        /// From the first square on. Nil for one before the first day.
        let cells: [Cell?]
        /// In these parts, so much is out of scale.
        var apart: [String: Int] = [:]
    }
    /// Each part where it was awaited, even one that turned out to be empty: nothing moves under the eyes.
    func placed(like shape: Block) -> Block {
        var one = self
        one.parts = shape.parts.map { old in parts.first { $0.id == old.id } ?? Block(id: old.id, name: old.name, icon: old.icon, things: []) } + parts.filter { new in !shape.parts.contains { $0.id == new.id } }
        return one
    }
    /// Nothing is said of it as a whole, only of what is inside.
    func veiled() -> Block { var one = self; (one.sizes, one.counts) = ([.unknown: bytes], [.unknown: count]); return one }

    // MARK: finding a way

    private static let others = "others."
    /// What does not fit is one more block, that opens too.
    func shown(_ most: Int) -> [Block] {
        guard parts.count > most else { return parts }
        return parts.prefix(most - 1) + [rest(after: most - 1)]
    }
    /// Named after what comes before it: it is the same one in a window of another size.
    private func rest(after kept: Int) -> Block {
        Block(id: "\(Self.others)\(kept)", name: "\(parts.count - kept) others", icon: .dots, noun: noun, parts: Array(parts.dropFirst(kept)))
    }
    private func part(_ id: String) -> Block? {
        if let part = parts.first(where: { $0.id == id }) { return part.opens && part.door == nil ? part : nil }
        guard id.hasPrefix(Self.others), let kept = Int(id.dropFirst(Self.others.count)), kept < parts.count else { return nil }
        return rest(after: kept)
    }

    /// This block, then each one opened on the way. It stops where the way is gone.
    func way(_ trail: [String]) -> [Block] {
        var way = [self]
        for id in trail { guard let next = way[way.count - 1].part(id) else { break }; way.append(next) }
        return way
    }
    /// The path without what is gone.
    func left(of trail: [String]) -> [String] { Array(trail.prefix(way(trail).count - 1)) }
    /// A page with a single block says nothing: straight to what it holds.
    func opened(_ trail: [String]) -> [String] {
        var trail = left(of: trail), last = way(trail).last!
        while last.parts.count == 1, !last.isStory, last.parts[0].door == nil { last = last.parts[0]; trail.append(last.id) }
        return trail
    }
    /// From another page: as far as there is something, then as a click would open it.
    func reached(_ trail: [String]) -> [String] { left(of: trail).isEmpty ? [] : opened(trail) }
    /// The pages to go back to, from the top, that is always one. The ones that were skipped on the way in are skipped on the way out.
    func steps(_ trail: [String]) -> [[String]] {
        let way = way(trail)
        return way.indices.dropLast().filter { $0 == 0 || way[$0].parts.count > 1 || way[$0].isStory }.map { Array(trail.prefix($0)) }
    }

    /// What a column shows of one of its colours.
    struct Slice: Equatable, Sendable {
        /// Nil when a click opens the whole block.
        let part: String?
        let name: String
        /// All it stands for, when there was no room for each.
        let names: [String]
        let noun: String
        var marks: Set<Owner> = []
        let state: State
        let bytes: Int
        let count: Int
        var about = ""
    }
    func slices(_ state: State, most: Int = 4) -> [Slice] {
        guard let bytes = sizes[state], let count = counts[state] else { return [] }
        guard !parts.isEmpty else { return [Slice(part: nil, name: Dustpaw.count(count, noun), names: [name], noun: noun, marks: marks, state: state, bytes: bytes, count: count, about: about)] }
        // Asked at each change of size, for hundreds of parts: only the ones on screen are made.
        let all = parts.indices.compactMap { index in parts[index].sizes[state].map { (index: index, bytes: $0) } }.sorted { $0.bytes > $1.bytes }
        func whose(_ part: Block) -> Set<Owner> { part.owner.map { part.marks.union([$0]) } ?? part.marks }
        let shown = all.prefix(all.count > most ? most - 1 : most).map { one in let part = parts[one.index]; return Slice(part: part.id, name: part.name, names: [part.name], noun: part.noun, marks: whose(part), state: state, bytes: one.bytes, count: part.counts[state]!, about: part.about) }
        guard all.count > most else { return shown }
        let rest = all.dropFirst(most - 1).map { parts[$0.index] }, nouns = Set(rest.map(\.noun))
        return shown + [Slice(part: nil, name: "\(rest.count) others", names: rest.map(\.name), noun: nouns.count == 1 ? nouns.first! : noun, marks: rest.reduce(into: []) { $0.formUnion(whose($1)) }, state: state, bytes: rest.reduce(0) { $0 + $1.sizes[state]! }, count: rest.reduce(0) { $0 + $1.counts[state]! })]
    }
}

/// "118 GB", "34.2 GB": enough to compare blocks.
func brief(_ size: Int) -> String {
    var value = Double(size), unit = 0
    while value >= 999.5, unit < 4 { value /= 1000; unit += 1 }
    let digits = unit < 3 || value >= 99.95 ? 0 : 1
    return value.formatted(.number.precision(.fractionLength(0...digits)).locale(english)) + "\u{00A0}" + ["bytes", "KB", "MB", "GB", "TB"][unit]
}

/// What the pointer or the arrows are on: a column, or one slice of it.
struct Aim: Hashable, Sendable {
    let block: String
    /// Its place in the column, from the top.
    var slice: Int?
}

/// Where everything goes on a page of blocks. No drawing here: the pointer, the arrows, the zoom and VoiceOver ask it the same way.
struct Shelf: Equatable {
    struct Bar: Equatable { let slice: Block.Slice; let frame: CGRect }
    struct Label: Equatable { let state: Block.State; let bytes: Int; let y: Double }
    struct Column: Equatable, Identifiable {
        let block: Block
        /// In the page. The bars and the labels are placed in the column.
        let frame: CGRect
        let labels: [Label]
        let bars: [Bar]
        /// What a square says instead of its whole name: "22".
        var short: String?
        var id: String { block.id }
    }
    /// The days of the week, and the squares with nothing.
    struct Note: Equatable { let text: String; let frame: CGRect; var isHead = false }
    let columns: [Column]
    var notes: [Note] = []

    /// `widest` leaves room next to a block for its small card.
    static let gap = 10.0, inset = 6.0, head = 118.0, widest = 340.0
    /// With a row of logos.
    static let tall = 138.0
    private static let label = 20.0, between = 2.0, thinnest = 3.0

    /// As many blocks as there is room for: 12 at most.
    static func most(in width: Double) -> Int { max(3, min(12, Int((width + gap) / (102 + gap)))) }

    /// The heights share one scale: the biggest block fills its column. A column has a head, the same for all.
    init(_ blocks: [Block], in size: CGSize) {
        let head = blocks.allSatisfy(\.marks.isEmpty) ? Self.head : Self.tall
        let width = min(Self.widest, (size.width - Self.gap * Double(blocks.count - 1)) / Double(max(1, blocks.count))), room = max(60, size.height - head - Self.inset)
        let slices = blocks.map { block in Block.State.allCases.map { block.slices($0) }.filter { !$0.isEmpty } }
        /// What the labels, the gaps and the thinnest bars take, whatever the sizes.
        func fixed(_ groups: [[Block.Slice]]) -> Double { groups.reduce(-Self.between) { $0 + Self.label + Double($1.count) * (Self.thinnest + Self.between) } + Double(max(0, groups.count - 1)) * 4 }
        var scale = Double.infinity
        for (block, groups) in zip(blocks, slices) where block.bytes > 0 { scale = min(scale, max(0, room - fixed(groups)) / Double(block.bytes)) }
        if !scale.isFinite { scale = 0 }
        columns = zip(blocks, slices).enumerated().map { index, pair in
            let (block, groups) = pair
            var y = size.height - Self.inset - fixed(groups) - Double(block.bytes) * scale, labels: [Label] = [], bars: [Bar] = []
            for (place, group) in groups.enumerated() {
                if place > 0 { y += 4 }
                labels.append(Label(state: group[0].state, bytes: group.reduce(0) { $0 + $1.bytes }, y: y))
                y += Self.label
                for slice in group {
                    let height = Self.thinnest + Double(slice.bytes) * scale
                    bars.append(Bar(slice: slice, frame: CGRect(x: Self.inset, y: y, width: width - 2 * Self.inset, height: height)))
                    y += height + Self.between
                }
            }
            return Column(block: block, frame: CGRect(x: Double(index) * (width + Self.gap), y: 0, width: width, height: size.height), labels: labels, bars: bars)
        }
    }

    /// Whatever a block opens on.
    init(of block: Block, in size: CGSize) {
        if let grid = block.grid { self.init(grid, block.parts, in: size) } else { self.init(block.shown(Self.most(in: size.width)), in: size) }
    }
    private init(_ grid: Block.Grid, _ parts: [Block], in size: CGSize) {
        let gap = 8.0, top = grid.heads.isEmpty ? 0.0 : 22.0, across = Double(grid.columns), down = Double((grid.cells.count + grid.columns - 1) / grid.columns)
        let width = (Double(size.width) - gap * (across - 1)) / across, height = (Double(size.height) - top - gap * (down - 1)) / down
        func frame(_ place: Int) -> CGRect { CGRect(x: Double(place % grid.columns) * (width + gap), y: top + Double(place / grid.columns) * (height + gap), width: width, height: height) }
        /// One bar for each colour, under the name and the size.
        let bars = Dictionary(uniqueKeysWithValues: parts.map { block in (block.id, Block.State.allCases.flatMap { block.slices($0, most: 1) }) })
        func room(_ id: String) -> Double { max(0, height - Self.square - Self.inset - Double(bars[id]!.count) * (Self.thinnest + Self.between)) }
        var scale = Double.infinity
        for block in parts {
            let bytes = block.bytes - (grid.apart[block.id] ?? 0)
            if bytes > 0 { scale = min(scale, room(block.id) / Double(bytes)) }
        }
        if !scale.isFinite { scale = 0 }
        let known = Dictionary(uniqueKeysWithValues: parts.map { ($0.id, $0) })
        var columns: [Column] = [], notes = grid.heads.enumerated().map { Note(text: $1, frame: CGRect(x: frame($0).minX, y: 0, width: width, height: 18), isHead: true) }
        for (place, cell) in grid.cells.enumerated() {
            guard let cell else { continue }
            guard let block = known[cell.id] else { notes.append(Note(text: cell.name, frame: frame(place))); continue }
            var y = height - Self.inset, left = room(cell.id), stack: [Bar] = []
            for slice in bars[cell.id]!.reversed() {
                // What is out of scale takes what is left.
                let tall = min(left, slice.state == .unknown && grid.apart[cell.id] != nil ? .infinity : Double(slice.bytes) * scale)
                left -= tall; y -= tall + Self.thinnest
                stack.insert(Bar(slice: slice, frame: CGRect(x: Self.inset, y: y, width: width - 2 * Self.inset, height: tall + Self.thinnest)), at: 0)
                y -= Self.between
            }
            columns.append(Column(block: block, frame: frame(place), labels: [], bars: stack, short: cell.name))
        }
        (self.columns, self.notes) = (columns, notes)
    }
    /// The name and the size, in a square.
    private static let square = 42.0

    func aim(at point: CGPoint) -> Aim? {
        guard let column = columns.first(where: { $0.frame.contains(point) && $0.block.opens }) else { return nil }
        // Its colours are too small to be places of their own.
        if column.short != nil { return Aim(block: column.id) }
        // The gaps belong to the bars: a thin one is easier to catch.
        let y = point.y - column.frame.minY, slice = column.bars.firstIndex { $0.frame.insetBy(dx: 0, dy: -1).minY <= y && y < $0.frame.insetBy(dx: 0, dy: -1).maxY }
        return Aim(block: column.id, slice: slice)
    }
    func column(_ aim: Aim) -> Column? { columns.first { $0.id == aim.block } }
    func frame(of aim: Aim) -> CGRect? {
        guard let column = column(aim) else { return nil }
        guard let slice = aim.slice else { return column.frame }
        guard column.bars.indices.contains(slice) else { return nil }
        return column.bars[slice].frame.offsetBy(dx: column.frame.minX, dy: column.frame.minY)
    }
    /// Where a page grows from: the slice someone clicked, or the block.
    func frame(of trail: ArraySlice<String>) -> CGRect? {
        guard let block = trail.first, let column = columns.first(where: { $0.id == block }) else { return nil }
        let slice = column.short != nil ? nil : trail.dropFirst().first.flatMap { part in column.bars.firstIndex { $0.slice.part == part } }
        return frame(of: Aim(block: block, slice: slice))
    }

    enum Arrow { case left, right, up, down }
    /// From a column, down goes to its first slice. Left and right keep to the same kind of place.
    func next(from aim: Aim?, _ arrow: Arrow) -> Aim? {
        let columns = columns.filter(\.block.opens)
        guard let aim, let index = columns.firstIndex(where: { $0.id == aim.block }) else { return columns.first.map { Aim(block: $0.id) } }
        let column = columns[index]
        if column.short != nil {
            let isBack = arrow == .left || arrow == .up
            guard arrow == .up || arrow == .down else { return Aim(block: columns[min(max(index + (isBack ? -1 : 1), 0), columns.count - 1)].id) }
            // The closest row with something, then the closest square.
            let others = columns.filter { isBack ? $0.frame.minY < column.frame.minY : $0.frame.minY > column.frame.minY }
            return Aim(block: others.min { a, b in (abs(a.frame.minY - column.frame.minY), abs(a.frame.minX - column.frame.minX)) < (abs(b.frame.minY - column.frame.minY), abs(b.frame.minX - column.frame.minX)) }?.id ?? column.id)
        }
        switch arrow {
        case .left, .right:
            let other = columns[min(max(index + (arrow == .left ? -1 : 1), 0), columns.count - 1)]
            return other.id == column.id ? aim : Aim(block: other.id, slice: aim.slice.flatMap { other.bars.isEmpty ? nil : min($0, other.bars.count - 1) })
        case .up: return Aim(block: column.id, slice: aim.slice.flatMap { $0 == 0 ? nil : $0 - 1 })
        case .down: return column.bars.isEmpty ? aim : Aim(block: column.id, slice: min((aim.slice ?? -1) + 1, column.bars.count - 1))
        }
    }
}
