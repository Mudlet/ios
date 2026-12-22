import Foundation
import MudletCore
import MudletCoreTesting
import Testing

/// One map's room card, search, areas and edits, and its moves by touch, against the fake engine's map
@MainActor
@Suite struct MapRoomsTests {
    let frontend = RecordingFrontend()
    let engine: FakeEngine
    let session = FakeMapSession()
    let mover: MapMover
    let rooms: MapRooms
    // What MapRooms put off until the engine returned, run by the test
    let laterBlocks = LaterBlocks()

    final class LaterBlocks {
        var blocks: [@MainActor () -> Void] = []
        @MainActor func run() {
            let now = blocks
            blocks = []
            now.forEach { $0() }
        }
    }

    init() throws {
        engine = FakeEngine(game: .demo, frontend: frontend)
        engine.map = session
        let blocks = laterBlocks
        let clockBox = ClockBox()
        self.clockBox = clockBox
        mover = MapMover(target: .app, engine: engine, now: { clockBox.now })
        rooms = MapRooms(target: .app, engine: engine, mover: mover, later: { blocks.blocks.append($0) })
        try engine.setAppMapSize(Size(width: 300, height: 200), scale: 1)
        frame()
    }

    final class ClockBox { var now = 0.0 }
    let clockBox: ClockBox

    /// The engine's last frame, given to both as the map view would
    func frame() {
        let view = session.frame()?.view
        mover.onFrame(view)
        rooms.onFrame(view)
    }

    @Test func aRoomAskedForShowsAndARefusalClosesIt() throws {
        try rooms.ask(6)
        #expect(rooms.room?.name == "Village Square")
        #expect(rooms.room?.steps == 2)
        #expect(throws: EngineRefusal("no room 99")) { try rooms.ask(99) }
        #expect(rooms.room == nil)
    }

    @Test func theRoomShownIsAskedForOnceAMapFileThatHeldItIsDone() throws {
        try rooms.ask(6)
        try rooms.walk(5)
        var busy = true
        rooms.held = { busy }
        frame()
        laterBlocks.run()
        #expect(rooms.room?.steps == 2, "held")
        busy = false
        rooms.askHeld()
        #expect(rooms.room?.steps == 1)
    }

    @Test func theRoomShownIsAskedForAgainOnceThePlayerMovesAfterTheEngineReturns() throws {
        try rooms.ask(6)
        try rooms.walk(5)
        frame()
        // Not from inside the frame's call
        #expect(rooms.room?.steps == 2)
        laterBlocks.run()
        #expect(rooms.room?.steps == 1)
        // A frame with the player where they were asks nothing
        frame()
        #expect(laterBlocks.blocks.isEmpty)
    }

    @Test func aRoomDeletedBeforeItIsAskedForAgainClosesWithTheRefusal() throws {
        try engine.setMapViewOnly(false)
        try rooms.addRoom(3, direction: "n")
        let added = try #require(rooms.room?.id)
        session.map.rooms[added] = nil
        try engine.setPlayerRoom(3)
        frame()
        laterBlocks.run()
        #expect(rooms.room == nil)
        #expect(rooms.refusal == "no room \(added)")
        try rooms.ask(1)
        #expect(rooms.refusal == nil)
    }

    @Test func aSearchKeepsItsTextAndShowingARoomClosesIt() throws {
        try rooms.find("village")
        #expect(rooms.search?.text == "village")
        #expect(rooms.search?.rooms.map(\.id) == [6, 8])
        try rooms.showRoom(8)
        #expect(rooms.search == nil)
        frame()
        #expect(mover.view?.areaName == "Village")
        #expect(!mover.following)
        try mover.followPlayer()
        frame()
        #expect(mover.following)
        #expect(mover.view?.areaName == "Castle")
    }

    @Test func levelsAndAreasDropTheMovesNotYetDrawn() throws {
        try rooms.askAreas()
        #expect(rooms.areas?.map(\.name) == ["Castle", "Village"])
        try mover.move(dx: 10, dy: 0, zoom: 1, about: MapPoint(150, 100), middle: MapPoint(150, 100))
        #expect(mover.shift != .none)
        try rooms.showLevel(1)
        #expect(mover.shift == .none)
        frame()
        #expect(mover.view?.level == 1)
        try rooms.showArea(2)
        frame()
        #expect(mover.view?.areaName == "Village")
        #expect(throws: EngineRefusal("no level 7")) { try rooms.showLevel(7) }
    }

    @Test func anExitLedToTheNextRoomTapped() throws {
        try engine.setMapViewOnly(false)
        try rooms.ask(3)
        rooms.pickExitRoom(MapRooms.ExitLink(room: 3, direction: "n", bothWays: true))
        #expect(rooms.linking != nil)
        #expect(try rooms.link(to: 2))
        #expect(rooms.linking == nil)
        #expect(rooms.room?.exits.map(\.to) == [2, 1])
        // The way back replaces the Throne Room's exit south, as Mudlet's does
        #expect(try engine.roomInfo(2).exits.map(\.to) == [3])
        // With none waiting, a tap leads nowhere
        #expect(try !rooms.link(to: 5))
    }

    @Test func aRefusedEditLeavesTheRoomShownAsItWas() throws {
        try rooms.ask(3)
        #expect(throws: EngineRefusal("the map is not being edited")) { try rooms.edit(3, edit: RoomEdit(name: "Pantry")) }
        #expect(rooms.room?.name == "Kitchen")
        try engine.setMapViewOnly(false)
        try rooms.edit(3, edit: RoomEdit(name: "Pantry"))
        #expect(rooms.room?.name == "Pantry")
        try rooms.renameArea(1, name: "Keep")
        #expect(rooms.room?.area == "Keep")
        try rooms.delete(3)
        #expect(rooms.room == nil)
    }

    @Test func aDragIsSentAtMostEveryFiftyMillisecondsAndAllOfItAsItLifts() throws {
        let middle = MapPoint(150, 100)
        clockBox.now = 10
        try mover.move(dx: 5, dy: 0, zoom: 1, about: middle, middle: middle)
        #expect(session.frame()?.view?.moved == 1)
        clockBox.now = 10.02
        try mover.move(dx: 5, dy: 0, zoom: 1, about: middle, middle: middle)
        try mover.move(dx: 5, dy: 0, zoom: 1, about: middle, middle: middle)
        #expect(session.frame()?.view?.moved == 1)
        // Shown moved by all three, the engine having drawn the first
        frame()
        #expect(mover.shift.x == 10)
        #expect(mover.sent == 1)
        #expect(try mover.flush())
        // Nothing left to send
        #expect(try !mover.flush())
        #expect(mover.sent == 2)
        frame()
        #expect(mover.view?.moved == 2)
        #expect(mover.shift == .none)
        #expect(mover.view?.rooms.first { $0.id == 1 }?.position == Point(x: 165, y: 100))
    }

    @Test func aRefusedMoveIsNotShown() throws {
        try engine.setAppMapSize(.zero, scale: 1)
        let middle = MapPoint(150, 100)
        #expect(throws: EngineRefusal("no map is drawn")) {
            try mover.move(dx: 5, dy: 0, zoom: 1, about: middle, middle: middle)
        }
        #expect(mover.shift == .none)
    }
}
