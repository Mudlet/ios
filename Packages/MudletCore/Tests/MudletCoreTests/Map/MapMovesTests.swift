import Testing
@testable import MudletCore

/// A map's drags and pinches, shown at once and sent as moveMap
struct MapMovesTests {
    let middle = MapPoint(200, 150)
    let hall = MapRoomPlace(id: 1, position: Point(x: 200, y: 150), name: "Great Hall")
    let kitchen = MapRoomPlace(id: 2, position: Point(x: 230, y: 150), name: "Kitchen")

    // As Android's test_mudlet_engine.py's map_moves(): 20 rooms across a frame 300 high, so rooms of 15 pixels
    func view(moved: Int64 = 0, zoom: Double = 20, following: Bool = true) -> MapViewInfo {
        MapViewInfo(area: 1, areaName: "Castle", level: 0, zoom: zoom, minZoom: 3, maxZoom: 30, following: following, playerRoom: 1, roomSize: 300 / zoom, moved: moved, rooms: [hall, kitchen])
    }

    func expectPoint(_ expected: MapPoint, _ actual: MapPoint, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(abs(expected.x - actual.x) < 1e-9, "x", sourceLocation: sourceLocation)
        #expect(abs(expected.y - actual.y) < 1e-9, "y", sourceLocation: sourceLocation)
    }

    @Test func aShiftAppliesInvertsAndComposesAsMoveMapDoes() {
        let shift = MapShift.of(dx: 30, dy: 0, zoom: 2, about: MapPoint(230, 150))
        // The pan puts room 1 at 230, where the zoom about it leaves it; room 2, 30 to its right, goes to 60 to its right
        expectPoint(MapPoint(230, 150), shift.apply(MapPoint(200, 150)))
        expectPoint(MapPoint(290, 150), shift.apply(MapPoint(230, 150)))
        expectPoint(MapPoint(200, 150), shift.invert(MapPoint(230, 150)))
        let both = MapShift.of(dx: 10, dy: 5, zoom: 1, about: middle).then(.of(dx: 0, dy: 0, zoom: 0.5, about: middle))
        expectPoint(MapPoint(105, 77.5), both.apply(MapPoint(0, 0)))
    }

    @Test func nothingMovesWithoutAView() {
        var moves = MapMoves()
        let movedBlind = moves.move(dx: 10, dy: 0, zoom: 1, about: middle, middle: middle)
        #expect(!movedBlind)
        let flushedBlind = moves.flush()
        #expect(flushedBlind == nil)
        moves.onFrame(view())
        let moved = moves.move(dx: 10, dy: 0, zoom: 1, about: middle, middle: middle)
        #expect(moved)
        moves.onFrame(nil)
        #expect(moves.shift == .none)
        let flushed = moves.flush()
        #expect(flushed == nil)
    }

    @Test func movesAreShownUntilAFrameDrawsThem() throws {
        var moves = MapMoves()
        moves.onFrame(view())
        moves.move(dx: 10, dy: 0, zoom: 1, about: middle, middle: middle)
        moves.move(dx: 20, dy: 0, zoom: 1, about: middle, middle: middle)
        #expect(moves.pending)
        let flushed = moves.flush()
        let first = try #require(flushed)
        #expect(first == MapMove(seq: 1, dx: 30, dy: 0, zoom: 1, about: middle))
        #expect(!moves.pending)
        moves.move(dx: 0, dy: 0, zoom: 2, about: MapPoint(230, 150), middle: middle)
        let flushedAgain = moves.flush()
        let second = try #require(flushedAgain)
        #expect(second.seq == 2)
        #expect(abs(second.zoom - 2) < 1e-9)
        // The engine's next frame has only the first: the second is still shown, and both until then
        expectPoint(MapPoint(290, 150), moves.shift.apply(MapPoint(230, 150)))
        moves.onFrame(view(moved: 1))
        expectPoint(MapPoint(230, 150), moves.shift.apply(MapPoint(230, 150)))
        expectPoint(MapPoint(290, 150), moves.shift.apply(MapPoint(260, 150)))
        moves.onFrame(view(moved: 2, zoom: 10))
        #expect(moves.shift == .none)
    }

    @Test func movesAreCountedOnFromAnEarlierUIs() {
        var moves = MapMoves()
        moves.onFrame(view(moved: 57))
        moves.move(dx: 10, dy: 0, zoom: 1, about: middle, middle: middle)
        let flushed = moves.flush()
        #expect(flushed?.seq == 58)
        // A frame drawn before the engine had it still shows the move
        moves.onFrame(view(moved: 57))
        #expect(abs(moves.shift.x - 10) < 1e-9)
    }

    @Test func aFlushedMoveIsWhatTheEngineMakesOfIt() throws {
        var moves = MapMoves()
        moves.onFrame(view())
        moves.move(dx: 12, dy: -7, zoom: 1, about: middle, middle: middle)
        moves.move(dx: 0, dy: 0, zoom: 1.5, about: MapPoint(50, 80), middle: middle)
        moves.move(dx: -3, dy: 4, zoom: 0.9, about: MapPoint(120, 10), middle: middle)
        let shown = moves.shift
        let flushed = moves.flush()
        let move = try #require(flushed)
        let sent = MapShift.of(dx: move.dx, dy: move.dy, zoom: move.zoom, about: move.about)
        #expect(abs(shown.scale - sent.scale) < 1e-9)
        #expect(abs(shown.x - sent.x) < 1e-9)
        #expect(abs(shown.y - sent.y) < 1e-9)
    }

    @Test func theZoomStaysWithinTheFramesBounds() {
        var moves = MapMoves()
        moves.onFrame(view())
        // 20 rooms across, at least 3: zoomed in by at most 20 / 3
        moves.move(dx: 0, dy: 0, zoom: 100, about: middle, middle: middle)
        #expect(abs(moves.shift.scale - 20.0 / 3) < 1e-9)
        moves.move(dx: 0, dy: 0, zoom: 2, about: middle, middle: middle)
        #expect(abs(moves.shift.scale - 20.0 / 3) < 1e-9)
        // And out to at most 30 across
        moves.move(dx: 0, dy: 0, zoom: 0.0001, about: middle, middle: middle)
        #expect(abs(moves.shift.scale - 20.0 / 30) < 1e-9)
        let zoomedToNothing = moves.move(dx: 0, dy: 0, zoom: 0, about: middle, middle: middle)
        #expect(!zoomedToNothing)
        let movedByNaN = moves.move(dx: .nan, dy: 0, zoom: 1, about: middle, middle: middle)
        #expect(!movedByNaN)
    }

    @Test func aPanOrAZoomOffTheMiddleStopsFollowingAndAZoomAboutItDoesNot() {
        var moves = MapMoves()
        moves.onFrame(view())
        moves.move(dx: 0, dy: 0, zoom: 2, about: middle, middle: middle)
        #expect(moves.following)
        moves.move(dx: 0, dy: 0, zoom: 0.5, about: MapPoint(10, 10), middle: middle)
        #expect(!moves.following)
        _ = moves.flush()
        #expect(!moves.following)
        // Until the frame that draws it, which says itself whether the map follows
        moves.onFrame(view(moved: 1, following: false))
        #expect(!moves.following)
        moves.onFrame(view(moved: 1, following: true))
        #expect(moves.following)
        moves.move(dx: 5, dy: 0, zoom: 1, about: middle, middle: middle)
        #expect(!moves.following)
        moves.clear()
        #expect(moves.following)
        #expect(moves.shift == .none)
    }

    @Test func aTapFindsTheNearestRoomWithinReach() {
        var moves = MapMoves()
        moves.onFrame(view())
        #expect(moves.roomAt(MapPoint(212, 160), reach: 20) == hall)
        #expect(moves.roomAt(MapPoint(218, 150), reach: 20) == kitchen)
        #expect(moves.roomAt(MapPoint(100, 100), reach: 20) == nil)
        // A room's own cell is in reach however small the reach
        #expect(moves.roomAt(MapPoint(206, 150), reach: 1) == hall)
        // Where the room is shown, with the moves not yet drawn
        moves.move(dx: 30, dy: 0, zoom: 1, about: middle, middle: middle)
        #expect(moves.roomAt(MapPoint(230, 150), reach: 1) == hall)
        expectPoint(MapPoint(260, 150), moves.shown(kitchen))
    }

    @Test func aDragOfARoomGoesByWholeRoomsAsShown() {
        var moves = MapMoves()
        #expect(moves.roomsMoved(from: middle, to: MapPoint(260, 150)) == nil)
        moves.onFrame(view())
        // Rooms 15 pixels apart: 37 to the right and 22 up is 2 east and 1 north, the frame's y going down
        #expect(moves.roomsMoved(from: middle, to: MapPoint(237, 128)).map { [$0.east, $0.north] } == [2, 1])
        #expect(moves.roomsMoved(from: middle, to: MapPoint(185, 195)).map { [$0.east, $0.north] } == [-1, -3])
        // Less than half a room is no move
        #expect(moves.roomsMoved(from: middle, to: MapPoint(207, 143)) == nil)
        // Zoomed in twice as shown, rooms are 30 apart
        moves.move(dx: 0, dy: 0, zoom: 2, about: middle, middle: middle)
        #expect(moves.roomsMoved(from: middle, to: MapPoint(237, 150)).map { [$0.east, $0.north] } == [1, 0])
    }
}
