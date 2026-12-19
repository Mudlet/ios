import Testing

@testable import MudletCore

// The ways out of the player's room for the Room exits pad: Android's PlayerExitsTest, without its request ids and
// late answers, as roomInfo answers at once here
@MainActor
@Suite struct PlayerExitsTests {
    private final class Engine {
        var rooms: [Int: RoomDetails] = [:]
        var asked: [Int] = []
    }

    private func view(player: Int) -> MapViewInfo { MapViewInfo(area: 1, areaName: "Area", zoom: 1, playerRoom: player) }
    private func room(_ id: Int, _ directions: String...) -> RoomDetails {
        RoomDetails(id: id, name: "Room \(id)", exits: directions.map { RoomExitInfo(direction: $0, to: id + 1) })
    }

    private func exits(_ engine: Engine, changes: @escaping ([Set<MovementKey>?]) -> Void = { _ in }) -> PlayerExits {
        var seen: [Set<MovementKey>?] = []
        return PlayerExits(
            roomInfo: { (id: Int) throws(EngineRefusal) -> RoomDetails in
                engine.asked.append(id)
                guard let room = engine.rooms[id] else { throw EngineRefusal("no such room") }
                return room
            },
            onChange: {
                seen.append($0)
                changes(seen)
            })
    }

    @Test func aFrameWithThePlayersRoomAsksForItAndGivesTheTwelveWaysItHas() {
        let engine = Engine()
        engine.rooms[7] = room(7, "n", "se", "up", "out", "climb rope")
        var changes: [Set<MovementKey>?] = []
        let exits = exits(engine) { changes = $0 }
        exits.watch(true)
        exits.onFrame(.app, view: view(player: 7))
        #expect(engine.asked == [7])
        #expect(exits.exits == [.north, .southeast, .up, .out])
        #expect(changes == [[.north, .southeast, .up, .out]])
    }

    @Test func onlyWhileThePadWatchesIsAnythingAskedOrKept() {
        let engine = Engine()
        engine.rooms[7] = room(7, "n")
        let exits = exits(engine)
        exits.onFrame(.app, view: view(player: 7))
        #expect(engine.asked.isEmpty, "no Room exits pad, no request")
        exits.watch(true)
        #expect(exits.exits == [.north])
        exits.watch(false)
        #expect(exits.exits == nil, "not kept for a pad that comes back later")
    }

    @Test func theSameRoomAgainAsksNothingAndAnotherRoomAsksAgain() {
        let engine = Engine()
        engine.rooms[7] = room(7, "n")
        engine.rooms[8] = room(8, "s")
        let exits = exits(engine)
        exits.watch(true)
        exits.onFrame(.app, view: view(player: 7))
        exits.onFrame(.app, view: view(player: 7))
        #expect(engine.asked == [7], "each frame of one room")
        exits.onFrame(.app, view: view(player: 8))
        #expect(exits.exits == [.south])
    }

    @Test func aMapWithNoRoomForThePlayerHasNoExits() {
        let engine = Engine()
        engine.rooms[7] = room(7, "n")
        var changes: [Set<MovementKey>?] = []
        let exits = exits(engine) { changes = $0 }
        exits.watch(true)
        exits.onFrame(.app, view: view(player: 0))
        #expect(exits.exits == nil)
        #expect(engine.asked.isEmpty)
        exits.onFrame(.app, view: view(player: 7))
        exits.onFrame(.app, view: nil)
        #expect(exits.exits == nil, "the map gone")
        #expect(changes == [[.north], nil])
    }

    @Test func theMapperWindowsRoomCountsWhileTheAppsMapHasNone() {
        let engine = Engine()
        engine.rooms[7] = room(7, "n")
        engine.rooms[9] = room(9, "e")
        let exits = exits(engine)
        exits.watch(true)
        exits.onFrame(.app, view: view(player: 7))
        exits.onFrame(.mapper, view: view(player: 9))
        #expect(engine.asked == [7], "the app's map first")
        exits.onFrame(.app, view: nil)
        #expect(exits.exits == [.east])
    }

    @Test func anEditOfThePlayersRoomChangesTheExits() {
        let engine = Engine()
        engine.rooms[7] = room(7, "n")
        let exits = exits(engine)
        exits.watch(true)
        exits.onFrame(.app, view: view(player: 7))
        exits.roomEdited(room(7, "n", "in"))
        #expect(exits.exits == [.north, .in])
        exits.roomEdited(room(9, "s"))
        #expect(exits.exits == [.north, .in], "another room's edit")
    }

    @Test func aRefusalLeavesTheRoomUnknown() {
        let engine = Engine()
        let exits = exits(engine)
        exits.watch(true)
        exits.onFrame(.app, view: view(player: 7))
        #expect(engine.asked == [7])
        #expect(exits.exits == nil, "a room the map does not have")
    }
}

// Which keys the Room exits pad has: Android's ExitsPad
@Suite struct RoomExitsKeysTests {
    private let all = PadDiagonals(game: "Game", on: true)
    private let straight = PadDiagonals(game: "Game", on: false)

    @Test func aKnownRoomHasItsWays() {
        #expect(PlayerExits.roomKeys([.north, .up], diagonals: all) == [.north, .up])
        #expect(PlayerExits.roomKeys([], diagonals: all) == [], "no way out, which the pad says")
    }

    @Test func anUnknownRoomHasEveryKey() {
        #expect(PlayerExits.roomKeys(nil, diagonals: all) == nil)
    }

    @Test func aRoomWithOnlyWaysThePadLacksHasEveryKeyItMay() {
        #expect(PlayerExits.roomKeys([.northeast, .southwest], diagonals: straight) == nil)
        #expect(PlayerExits.roomKeys([.northeast, .west], diagonals: straight) == [.northeast, .west], "the pad leaves the diagonal out")
    }
}
