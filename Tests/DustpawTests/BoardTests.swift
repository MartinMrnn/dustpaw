import Foundation
import Testing
@testable import Dustpaw

private let standard = Board.standard(hasBattery: true)
private func board(_ tiles: (WidgetKind, Int)...) -> Board { Board(tiles: tiles.map { .init(widget: $0.0, size: $0.1) }) }
private func place(_ board: Board, _ widget: WidgetKind) -> [Int]? { board.places[widget].map { [$0.row, $0.column, $0.size] } }

@Test func theFirstBoardIsTheOneBefore() {
    #expect(standard.tiles.map(\.widget) == [.processor, .memory, .disk, .network, .battery, .processes])
    #expect([.processor, .memory, .disk, .network, .battery, .processes].map { place(standard, $0) } == [[0, 0, 2], [0, 2, 2], [1, 0, 2], [1, 2, 2], [2, 0, 2], [2, 2, 2]])
    #expect(Board.standard(hasBattery: false).places[.battery] == nil && Board.standard(hasBattery: false).places.count == 6)
}

@Test func aSmallWidgetFillsTheGapBeforeIt() {
    let mixed = board((.processor, 1), (.memory, 2), (.disk, 2), (.uptime, 1))
    #expect(place(mixed, .memory) == [0, 1, 2] && place(mixed, .disk) == [1, 0, 2] && place(mixed, .uptime) == [0, 3, 1])
}

@Test func twelvePlacesAlwaysFit() {
    // Every order of small and medium widgets: enough places means a place for each.
    func check(_ sizes: [Int]) {
        let list = Board(tiles: zip(WidgetKind.allCases, sizes).map { .init(widget: $0, size: $1) })
        #expect(list.places.count == sizes.count, "\(sizes)")
        for size in 1...2 where sizes.count < 12 && sizes.reduce(size, +) <= 12 { check(sizes + [size]) }
    }
    check([])
}

@Test func addingRemovingAndResizing() throws {
    #expect(standard.adding(.uptime) == nil, "full")
    let roomy = standard.removing(.network)
    #expect(roomy.adding(.memory) == nil, "never twice")
    let more = try #require(roomy.adding(.uptime))
    #expect(place(more, .uptime) == [2, 2, 1] && more.resizing(.uptime, to: 2) == nil)
    #expect(try #require(standard.resizing(.memory, to: 1)).adding(.graphics) != nil)
    #expect(try #require(more.adding(.graphics)).resizing(.graphics, to: 2) == nil, "no room to grow")
}

@Test func aDroppedWidgetTakesTheNearestPlace() {
    // Barely lifted, nothing moves.
    let memory = standard.tiles[1]
    #expect(standard.dropping(memory, at: CGPoint(x: 3.1, y: 0.6)).board == standard)
    let moved = standard.dropping(memory, at: CGPoint(x: 1, y: 2.4))
    #expect(place(moved.board, .memory) == [2, 0, 2] && moved.out.isEmpty && moved.board.tiles.count == 6)
    // Past the edges, the nearest place still counts.
    #expect(place(standard.dropping(memory, at: CGPoint(x: 40, y: 40)).board, .memory) == [2, 2, 2])
}

@Test func onAFullBoardTheNearestWidgetsGiveWay() {
    let one = standard.dropping(.init(widget: .uptime, size: 1), at: CGPoint(x: 2.5, y: 1.5))
    #expect(one.out == [.network] && place(one.board, .uptime) == [1, 2, 1] && one.board.fits)
    let small = Board(tiles: WidgetKind.allCases.prefix(12).map { .init(widget: $0, size: 1) })
    let two = small.dropping(.init(widget: .cleanup, size: 2), at: CGPoint(x: 1, y: 0.5))
    #expect(Set(two.out) == [.processor, .memory] && place(two.board, .cleanup) == [0, 0, 2] && two.board.places.count == 11)
}

@Test func theArrowsMoveOneStep() throws {
    #expect(try #require(standard.moving(.memory, by: -1)).tiles.first?.widget == .memory)
    #expect(standard.moving(.processor, by: -1) == nil && standard.moving(.processes, by: 1) == nil)
    #expect(place(try #require(standard.moving(.memory, rows: 1)), .memory) == [1, 2, 2])
    #expect(standard.moving(.memory, rows: -1) == nil)
    // Uptime fills the gap in the first row: one step back in the list alone would not show.
    let mixed = board((.processor, 2), (.memory, 1), (.disk, 2), (.uptime, 1))
    #expect(place(try #require(mixed.moving(.uptime, by: -1)), .uptime) == [0, 2, 1])
}

@Test func aSavedBoardComesBack() {
    #expect(Board(saved: standard.saved) == standard)
    #expect(Board(saved: []) == Board(tiles: []), "everything was removed on purpose")
    #expect(Board(saved: ["{}", "memory", "memory 7"]) == nil)
    #expect(Board(saved: ["memory 1", "hologram 2", "memory 2", "uptime 2", "disk 2"]) == board((.memory, 1), (.disk, 2)))
    #expect(Board(saved: WidgetKind.allCases.map { "\($0.rawValue) 2" })?.tiles.count == 6, "too many: the first ones stay")
}
