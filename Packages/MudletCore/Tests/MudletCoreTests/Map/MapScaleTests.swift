import Testing

@testable import MudletCore

/// The map's rooms at a big MUD's size, 10,000 rooms and eight times that: a frame that lays out every one of them, the
/// taps on it, and a search's results that hold them all
struct MapScaleTests {
    static let rooms = 10000

    /// n rooms of a frame in a square grid, 10 pixels apart
    static func view(_ n: Int) -> MapViewInfo {
        let side = Int(Double(n).squareRoot().rounded(.up))
        let rooms = (0..<n).map {
            MapRoomPlace(
                id: $0 + 1, position: Point(x: Double($0 % side * 10), y: Double($0 / side * 10)),
                name: "Road \($0 + 1)")
        }
        return MapViewInfo(
            area: 1, areaName: "Roads", level: 0, zoom: 20, minZoom: 3, maxZoom: 30, playerRoom: 1, roomSize: 10,
            rooms: rooms)
    }

    /// n rooms a search found, in n / 10 areas
    static func found(_ n: Int) -> [RoomMatch] {
        (0..<n).map {
            RoomMatch(id: $0 + 1, name: "Road \($0 + 1)", areaId: $0 % (n / 10) + 1, area: "Area \($0 % (n / 10) + 1)")
        }
    }

    /// How many times as long work takes on 8 * n rooms as on n: about 8 where it takes as long as there are rooms, 64
    /// where it takes their square, so the tests' limit of 24 tells them apart. As LabelStyleTests' growth(), the time
    /// the thread itself ran, the least of five runs of each, taken in turns.
    static func growth<Input>(_ n: Int, _ make: (Int) -> Input, _ work: (Input) -> Void) -> Double {
        func seconds(_ input: Input) -> Double {
            let start = threadSeconds()
            work(input)
            return threadSeconds() - start
        }
        let short = make(n)
        let long = make(8 * n)
        var fastestShort = Double.infinity
        var fastestLong = Double.infinity
        for _ in 0..<5 {
            fastestShort = min(fastestShort, seconds(short))
            fastestLong = min(fastestLong, seconds(long))
        }
        return fastestLong / fastestShort
    }

    @Test func aFrameAndItsTapsTakeAsLongAsItHasRooms() {
        #expect(
            Self.growth(Self.rooms, Self.view) { view in
                var moves = MapMoves()
                moves.onFrame(view)
                moves.move(dx: 5, dy: 5, zoom: 1.1, about: MapPoint(50, 50), middle: MapPoint(50, 50))
                for tap in 0..<20 { _ = moves.roomAt(MapPoint(Double(tap * 10), Double(tap * 10)), reach: 4) }
            } < 24)
    }

    @Test func aSearchsResultsTakeAsLongAsTheyHaveRooms() {
        #expect(
            Self.growth(Self.rooms, Self.found) { rooms in
                _ = RoomSearch.roomAreas(rooms, least: 3)
                for room in rooms { _ = RoomSearch.matchRange(name: room.name, text: "road") }
            } < 24)
    }
}
