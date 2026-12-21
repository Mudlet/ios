import Foundation
import MudletCore
import MudletCoreTesting
import Testing

/// The fake engine's map: what the app's map asks of the engine, answered as Mudlet would
@MainActor
@Suite struct FakeMapTests {
    let frontend = RecordingFrontend()
    let engine: FakeEngine
    let session = FakeMapSession()

    init() {
        engine = FakeEngine(game: .demo, frontend: frontend)
        engine.map = session
    }

    var lastFrame: MapFrame? {
        for event in frontend.events.reversed() {
            if case let .appMap(frame) = event { return frame }
        }
        return nil
    }

    @Test func stepsGoTheShortestWayAndNeverThroughALock() {
        let map = FakeMap.demo
        #expect(map.path(to: 6) == [1, 5, 6])
        #expect(map.steps(to: 1) == 0)
        #expect(map.steps(to: 8) == 3)
        // The inn's cellar is behind a locked exit
        #expect(map.steps(to: 9) == -1)
        #expect(map.steps(to: 42) == -1)
    }

    @Test func findRoomsPutsTheNameItselfFirstThenItsStartThenTheRest() {
        let found = FakeMap.demo.find("village")
        #expect(found.rooms.map(\.id) == [6, 8])
        #expect(found.rooms.map(\.match) == [.prefix, .prefix])
        // Within a kind, the player's area first: the Great Hall is in the Castle, with the player
        #expect(FakeMap.demo.find("hall").rooms.map(\.id) == [1])
        #expect(FakeMap.demo.find("Kitchen").rooms.first?.match == .exact)
        #expect(FakeMap.demo.find("in").rooms.map(\.id) == [9, 8])
        #expect(FakeMap.demo.find("7").rooms.map(\.match) == [.id])
        #expect(FakeMap.demo.find(" ").rooms.isEmpty)
    }

    @Test func aSearchsStepsAreEachRoomsOwnThroughLockedRoomsAndExits() {
        var map = FakeMapScaleTests.grid(400)
        // The player's room locked, which a walk starts from all the same, and others locked, and exits
        for id in map.rooms.keys {
            if id == 1 || id % 7 == 0 { map.rooms[id]?.locked = true }
            if id % 5 == 0 { map.rooms[id]?.lockedExits = ["e", "n"] }
        }
        map.rooms[2]?.exits["out"] = 300
        var checked = Set<Int>()
        for id in map.rooms.keys {
            for room in map.find("Road \(id)").rooms {
                #expect(room.steps == map.steps(to: room.id), "room \(room.id)")
                checked.insert(room.id)
            }
        }
        #expect(checked.count == 400)
        #expect(map.find("Road 14").rooms.first?.steps == -1)
    }

    @Test func aRoomsDetailsNameItsExitsInMudletsOrder() throws {
        let hall = try engine.roomInfo(1)
        #expect(hall.name == "Great Hall")
        #expect(hall.area == "Castle")
        #expect(hall.steps == 0)
        #expect(hall.exits.map(\.direction) == ["n", "e", "s", "up"])
        #expect(hall.exits.first?.toName == "Throne Room")
        #expect(try engine.roomInfo(8).exits.first == RoomExitInfo(direction: "e", to: 9, toName: "Inn Cellar", locked: true))
        #expect(throws: EngineRefusal.self) { try engine.roomInfo(99) }
    }

    @Test func theAppsMapIsDrawnAtTheSizeAskedForAndStopsAtNone() throws {
        try engine.setAppMapSize(Size(width: 300, height: 200), scale: 2)
        let frame = try #require(lastFrame)
        #expect(frame.size == Size(width: 300, height: 200))
        // A PNG of twice the size
        #expect(frame.png.prefix(8) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        #expect(frame.png[16..<24] == Data([0, 0, 2, 88, 0, 0, 1, 144]))
        let view = try #require(frame.view)
        #expect(view.areaName == "Castle")
        #expect(view.levels == [0, 1])
        #expect(view.roomSize == 200 / FakeMapSession.startZoom)
        // The player's room in the middle
        #expect(view.rooms.first { $0.id == 1 }?.position == Point(x: 150, y: 100))
        try engine.setAppMapSize(.zero, scale: 1)
        #expect(frontend.events.last == .appMap(nil))
    }

    @Test func aMapThatComesLaterIsDrawnAtTheSizeAskedForBefore() throws {
        engine.map = nil
        try engine.setAppMapSize(Size(width: 300, height: 200), scale: 1)
        #expect(lastFrame == nil)
        engine.map = FakeMapSession()
        #expect(lastFrame?.size == Size(width: 300, height: 200))
        engine.refusesAppMapSize = true
        #expect(throws: EngineRefusal.self) { try engine.setAppMapSize(Size(width: 310, height: 200), scale: 1) }
    }

    @Test func aMoveIsDrawnAndSaysItsSeqAndAPanStopsFollowing() throws {
        try engine.setAppMapSize(Size(width: 300, height: 200), scale: 1)
        try engine.moveMap(.app, pan: Point(x: 30, y: 0), zoom: 1, about: Point(x: 150, y: 100), seq: 4)
        let view = try #require(lastFrame?.view)
        #expect(view.moved == 4)
        #expect(!view.following)
        #expect(view.rooms.first { $0.id == 1 }?.position == Point(x: 180, y: 100))
        try engine.followPlayer(.app)
        #expect(lastFrame?.view?.following == true)
        // Zoomed about the middle it follows still, and no further than the most
        try engine.moveMap(.app, pan: Point(x: 0, y: 0), zoom: 100, about: Point(x: 150, y: 100), seq: 5)
        #expect(lastFrame?.view?.following == true)
        #expect(lastFrame?.view?.zoom == FakeMapSession.minZoom)
        #expect(throws: EngineRefusal.self) { try engine.moveMap(.mapper, pan: Point(x: 1, y: 0), zoom: 1, about: .zero, seq: 6) }
    }

    @Test func aWalkMovesThePlayerThereAndTheMapFollows() throws {
        try engine.setAppMapSize(Size(width: 300, height: 200), scale: 1)
        try engine.walkToRoom(6)
        #expect(session.walks == [6])
        let view = try #require(lastFrame?.view)
        #expect(view.playerRoom == 6)
        #expect(view.areaName == "Village")
        #expect(throws: EngineRefusal("no path to room 9")) { try engine.walkToRoom(9) }
        #expect(throws: EngineRefusal("you are already there")) { try engine.walkToRoom(6) }
    }

    @Test func editsNeedTheMapEditedAndGiveTheRoomAsItIsThen() throws {
        #expect(throws: EngineRefusal("the map is not being edited")) { try engine.editRoom(3, edit: RoomEdit(name: "Pantry")) }
        try engine.setMapViewOnly(false)
        #expect(try engine.editRoom(3, edit: RoomEdit(name: "Pantry")).name == "Pantry")
        let added = try engine.addRoom(beside: 3, direction: "n")
        #expect(added.id == 10)
        #expect(added.exits == [RoomExitInfo(direction: "s", to: 3, toName: "Pantry")])
        #expect(try engine.setRoomExit(10, direction: "w", to: 2, bothWays: true).exits.map(\.direction) == ["s", "w"])
        #expect(try engine.roomInfo(2).exits.map(\.to) == [10, 1])
        #expect(try engine.lockRoomExit(10, direction: "w", locked: true).exits.last?.locked == true)
        try engine.deleteRoom(10)
        #expect(try engine.roomInfo(3).exits.map(\.direction) == ["w"])
        #expect(throws: EngineRefusal("the player is in room 1")) { try engine.deleteRoom(1) }
        try engine.renameArea(2, name: "Hamlet")
        #expect(try engine.mapAreas() == [MapAreaInfo(id: 1, name: "Castle"), MapAreaInfo(id: 2, name: "Hamlet")])
    }

    @Test func withoutAMapTheMapsCallsAreRefused() {
        let plain = FakeEngine(game: .demo, frontend: frontend)
        #expect(throws: EngineRefusal.self) { try plain.roomInfo(1) }
        #expect(throws: Never.self) { try plain.mapAreas() }
    }

    var lastMapperFrame: MapFrame?? {
        for event in frontend.events.reversed() {
            if case let .map(frame) = event { return .some(frame) }
        }
        return nil
    }

    @Test func aScriptsMapperIsAViewOfItsOwnDrawnWhilePlaced() throws {
        try engine.setAppMapSize(Size(width: 300, height: 200), scale: 1)
        #expect(lastMapperFrame == nil, "no mapper, no frames of it")
        session.showMapper(Size(width: 100, height: 100))
        try engine.setMapScale(3, density: 2)
        let frame = try #require(lastMapperFrame ?? nil)
        #expect(frame.size == Size(width: 100, height: 100))
        // Centred on the player from the first, as the app's map is
        #expect(frame.view?.areaName == "Castle")
        #expect(frame.view?.rooms.first { $0.id == 1 }?.position == Point(x: 50, y: 50))
        // Its PNG at the scale asked for
        #expect(frame.png[16..<24] == Data([0, 0, 1, 44, 0, 0, 1, 44]))
        // Panned, it leaves the app's map where it was
        try engine.moveMap(.mapper, pan: Point(x: 30, y: 0), zoom: 1, about: Point(x: 50, y: 50), seq: 2)
        #expect(lastMapperFrame??.view?.following == false)
        #expect(lastFrame?.view?.following == true)
        // Both follow the player to another room
        try engine.walkToRoom(6)
        #expect(lastMapperFrame??.view?.areaName == "Village")
        #expect(lastFrame?.view?.areaName == "Village")
        #expect(throws: EngineRefusal("scale out of range")) { try engine.setMapScale(9, density: 1) }
        session.showMapper(nil)
        #expect(frontend.events.last == .map(nil))
    }

    @Test func aDoubleClickOnARoomWalksThereAndAPressDoesNothing() throws {
        #expect(throws: EngineRefusal("no map is drawn")) { try engine.appMapPointer(PointerEvent(kind: .press)) }
        try engine.setAppMapSize(Size(width: 300, height: 200), scale: 1)
        let kitchen = try #require(lastFrame?.view?.rooms.first { $0.id == 3 })
        try engine.appMapPointer(PointerEvent(kind: .press, position: kitchen.position, button: 1, buttons: 1))
        #expect(session.walks.isEmpty)
        try engine.appMapPointer(PointerEvent(kind: .doubleClick, position: kitchen.position, button: 1, buttons: 1))
        #expect(session.walks == [3])
        // A room with no way there is no refusal, as Mudlet's map only says so in the game's text
        try engine.showRoom(.app, room: 9)
        let cellar = try #require(lastFrame?.view?.rooms.first { $0.id == 9 })
        try engine.appMapPointer(PointerEvent(kind: .doubleClick, position: cellar.position, button: 1, buttons: 1))
        #expect(session.walks == [3])
    }
}
