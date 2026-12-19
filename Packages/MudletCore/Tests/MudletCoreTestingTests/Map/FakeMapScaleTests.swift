import Foundation
import MudletCore
import MudletCoreTesting
import Testing

// The CPU time this thread has run, as MudletCoreTests' threadSeconds(), which this target cannot see
private func threadSeconds() -> Double {
    var now = timespec()
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &now)
    return Double(now.tv_sec) + Double(now.tv_nsec) / 1e9
}

/// The fake engine's map at a big MUD's size, 10,000 rooms and eight times that: its search and its frames
@MainActor
@Suite struct FakeMapScaleTests {
    static let rooms = 10000

    /// n rooms in a square grid in eight areas, each with its exits n, e, s and w to the rooms beside it, all named
    /// "Road" and their number, the player in the first
    static func grid(_ n: Int) -> FakeMap {
        let side = Int(Double(n).squareRoot().rounded(.up))
        let perArea = (n + 7) / 8
        var rooms: [FakeRoom] = []
        rooms.reserveCapacity(n)
        for id in 1...n {
            let x = (id - 1) % side
            let y = (id - 1) / side
            var exits: [String: Int] = [:]
            if x > 0 { exits["w"] = id - 1 }
            if x < side - 1, id < n { exits["e"] = id + 1 }
            if y > 0 { exits["s"] = id - side }
            if id + side <= n { exits["n"] = id + side }
            rooms.append(FakeRoom(id: id, name: "Road \(id)", area: (id - 1) / perArea + 1, x: x, y: y, exits: exits))
        }
        return FakeMap(
            areas: Dictionary(uniqueKeysWithValues: (1...8).map { ($0, "Area \($0)") }), rooms: rooms, player: 1)
    }

    /// How many times as long work takes on a map of 8 * n rooms as on one of n: about 8 where it takes as long as the
    /// map is large, 64 where it takes its square, so the tests' limit of 24 tells them apart. As LabelStyleTests'
    /// growth(), the time the thread itself ran, the least of five runs of each, taken in turns.
    static func growth(_ n: Int, _ work: (FakeMap) -> Void) -> Double {
        func seconds(_ map: FakeMap) -> Double {
            let start = threadSeconds()
            work(map)
            return threadSeconds() - start
        }
        let short = grid(n)
        let long = grid(8 * n)
        var fastestShort = Double.infinity
        var fastestLong = Double.infinity
        for _ in 0..<5 {
            fastestShort = min(fastestShort, seconds(short))
            fastestLong = min(fastestLong, seconds(long))
        }
        return fastestLong / fastestShort
    }

    @Test func aSearchThatFindsEveryRoomTakesAsLongAsTheMapIsLarge() {
        let found = Self.grid(Self.rooms).find("road")
        #expect(found.rooms.count == RoomList.maxRooms)
        #expect(found.more)
        // The player's room, then the nearest, all in the player's area
        #expect(found.rooms.prefix(3).map(\.steps) == [0, 1, 1])
        #expect(Self.growth(Self.rooms) { _ = $0.find("road") } < 24)
    }

    @Test func aFrameTakesAsLongAsTheMapIsLarge() {
        var drawn = 0
        #expect(
            Self.growth(Self.rooms) { map in
                let frontend = RecordingFrontend()
                let engine = FakeEngine(game: .demo, frontend: frontend)
                engine.map = FakeMapSession(map: map)
                try? engine.setAppMapSize(Size(width: 300, height: 200), scale: 1)
                drawn += frontend.events.count
            } < 24)
        // A frame each time
        #expect(drawn == 10)
    }

    @Test func aMoverTakesFramesAsLongAsTheyHaveRooms() {
        #expect(
            Self.growth(Self.rooms) { map in
                let mover = MapMover(target: .app, engine: FakeEngine(game: .demo, frontend: RecordingFrontend()))
                // The whole map laid out, twice, as frames that show the same rooms are each the engine's own
                for _ in 0..<2 {
                    let rooms = map.rooms.values.map {
                        MapRoomPlace(
                            id: $0.id, position: Point(x: Double($0.x * 10), y: Double($0.y * 10)), name: $0.name)
                    }
                    mover.onFrame(
                        MapViewInfo(
                            area: 1, zoom: 20, minZoom: 3, maxZoom: 30, playerRoom: 1, roomSize: 10, rooms: rooms))
                }
                _ = mover.roomAt(MapPoint(55, 55), reach: 4)
            } < 24)
    }
}
