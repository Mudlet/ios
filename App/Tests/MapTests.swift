import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

/// The map's words and colours, as the room card, the map info and the download and map file bars show them
struct MapTests {
    @Test func aRoomsDistanceAndExitsReadAsWords() {
        #expect(String(localized: .roomSteps(1)) == "1 step away")
        #expect(String(localized: .roomSteps(3)) == "3 steps away")
        #expect(String(localized: .roomPlace("Castle", 12)) == "Castle · room 12")
        #expect(String(localized: .roomExitLocked("east", "Inn Cellar")) == "east: Inn Cellar (locked)")
        #expect(RoomCard.way("ne").map { String(localized: $0) } == "northeast")
        // A special exit's command is its own name
        #expect(RoomCard.way("climb rope") == nil)
    }

    @Test func howADownloadAndAMapFileEndedReadAsWords() {
        #expect(String(localized: MapTransfers.text(.loaded(host: "example.org"))) == "Map downloaded from example.org")
        #expect(
            String(localized: MapTransfers.text(.failed(reason: "timed out"))) == "The map download failed: timed out")
        #expect(MapTransfers.failed(.failed(reason: "")))
        #expect(!MapTransfers.failed(.cancelled))
        let tooLarge = MapFileRun.Ended(seq: 1, job: .load, outcome: .failed(.tooLarge(mebibytes: 256)))
        #expect(
            String(localized: MapTransfers.text(tooLarge)) == "The map did not load: the file is larger than 256 MB")
        let saved = MapFileRun.Ended(seq: 2, job: .save(.json), outcome: .done)
        #expect(String(localized: MapTransfers.text(saved)) == "Map saved")
        let unshared = MapFileRun.Ended(seq: 3, job: .share, outcome: .failed(.engine("no rooms")))
        #expect(String(localized: MapTransfers.text(unshared)) == "The map was not saved: no rooms")
    }

    @Test func theMapInfosColoursAreTheEnginesOrNone() {
        #expect(MapInfoBox.color("#ff8000") != nil)
        #expect(MapInfoBox.color("ff8000") == nil)
        #expect(MapInfoBox.color("#ff80") == nil)
        #expect(MapInfoBox.color("") == nil)
    }

    @Test func aFramesPixelsAreWeighedAndItsBackgroundCutOutInTheDevicesByteOrder() throws {
        // A dark blue map with a white room: red and blue differ, so a byte order read the wrong way round is seen
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // Exactly these colours, not a wide gamut's
        format.preferredRange = .standard
        let png = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 80), format: format).pngData { context in
            UIColor(red: 0, green: 0, blue: 0x40 / 255.0, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 80))
            UIColor(red: 1, green: 0x80 / 255.0, blue: 0, alpha: 1).setFill()
            context.fill(CGRect(x: 30, y: 20, width: 40, height: 40))
        }
        let decoded = MapPixels.decode(png, cutOut: true)
        #expect(decoded.ground == TextBehindMap.Ground(background: 0x000040, solid: [0xFF8000]))
        #expect(decoded.tones != nil)
        let cut = try #require(decoded.cutOut?.cgImage)
        #expect(cut.width == 100 && cut.height == 80)
        #expect(MapPixels.decode(png, cutOut: false).cutOut == nil)
    }

    @MainActor @Test func aRefusedSizeIsAskedForAgainAndTheSameSizeNot() {
        let frontend = RecordingFrontend()
        let engine = FakeEngine(frontend: frontend)
        let model = AppMapModel(engine: engine)
        engine.map = FakeMapSession()
        engine.refusesAppMapSize = true
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        #expect(model.refusal != nil)
        engine.refusesAppMapSize = false
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        let drawn = frontend.events.filter { if case .appMap = $0 { true } else { false } }
        #expect(drawn.count == 1)
    }

    // A call that waited for the engine would hold the main thread until the file is loaded, and Cancel with it
    @MainActor @Test(.timeLimit(.minutes(1))) func theMapsSizesWaitWhileTheEngineHasAMapFile() async throws {
        let engine = FakeEngine()
        let session = FakeMapSession()
        engine.map = session
        let model = AppMapModel(engine: engine)
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        session.holdsFiles = true
        let file = FileManager.default.temporaryDirectory.appending(path: "held-\(UUID().uuidString).json")
        try Data("{}".utf8).write(to: file)
        #expect(model.files.beginLoad())
        model.files.staged(.success(file))
        #expect(engine.isFree, "until its window is up")
        while engine.isFree { try await Task.sleep(for: .milliseconds(5)) }
        model.ask(size: CGSize(width: 300, height: 150), scale: 2)
        #expect(session.frame()?.size == Size(width: 300, height: 200))
        #expect(model.refusal == nil)
        session.releaseFile()
        #expect(session.frame()?.size == Size(width: 300, height: 150))
    }

    @MainActor @Test func aSizeTakenClearsOnlyTheSizesRefusal() {
        let engine = FakeEngine()
        engine.map = FakeMapSession()
        engine.refusesAppMapSize = true
        let model = AppMapModel(engine: engine)
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        #expect(model.refusal != nil)
        engine.refusesAppMapSize = false
        model.ask(size: CGSize(width: 320, height: 200), scale: 2)
        #expect(model.refusal == nil)
        model.run { () throws(EngineRefusal) in throw EngineRefusal("busy") }
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        #expect(model.refusal == "busy")
        // Nor one of the same words as the size's, once the size's was dismissed
        engine.refusesAppMapSize = true
        model.ask(size: CGSize(width: 310, height: 200), scale: 2)
        let reason = model.refusal
        model.refusal = nil
        model.run { () throws(EngineRefusal) in throw EngineRefusal(reason ?? "") }
        engine.refusesAppMapSize = false
        model.ask(size: CGSize(width: 330, height: 200), scale: 2)
        #expect(model.refusal == reason)
    }

    @MainActor @Test func theMappersRefusedScaleIsAskedForAgainAndLeavesAnotherRefusalShown() {
        let engine = FakeEngine()
        let model = AppMapModel(engine: engine, target: .mapper)
        model.windowSize = Size(width: 300, height: 200)
        // A fake with no map refuses the scale
        model.ask(size: CGSize(width: 600, height: 400), scale: 2)
        #expect(model.refusal != nil)
        engine.map = FakeMapSession()
        model.ask(size: CGSize(width: 600, height: 400), scale: 2)
        model.ask(size: CGSize(width: 600, height: 400), scale: 2)
        // The fake records a call it refuses by its name alone
        #expect(
            engine.calls.filter { $0.hasPrefix("setMapScale") } == ["setMapScale(_:density:)", "setMapScale(4.0, 2.0)"])
        #expect(model.refusal == nil)
        model.run { () throws(EngineRefusal) in throw EngineRefusal("busy") }
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        #expect(model.refusal == "busy")
    }

    @MainActor @Test func aFoundRoomRefusedIsTold() {
        let engine = FakeEngine()
        engine.map = FakeMapSession()
        let model = AppMapModel(engine: engine)
        model.showFound(999_999)
        #expect(model.refusal != nil)
    }

    @MainActor @Test func aMoveHeldBackLeavesTheRefusalShownAndATapGoingThroughClearsIt() {
        let model = AppMapModel(engine: FakeEngine())
        model.run(repeating: true) { () throws(EngineRefusal) in throw EngineRefusal("gone") }
        model.run(repeating: true) {}
        #expect(model.refusal == "gone")
        model.run {}
        #expect(model.refusal == nil)
    }

    @Test func editingNamesRoomsAndWaysInWords() {
        #expect(MapWords.name(of: RoomDetails(id: 7)) == "Room 7")
        #expect(MapWords.name(of: RoomDetails(id: 7, name: "Smithy")) == "Smithy")
        #expect(MapWords.way("up") == "up")
        #expect(MapWords.way("climb rope") == "climb rope")
        #expect(MapWords.destination(of: RoomExitInfo(direction: "n", to: 9)) == "Room 9")
        #expect(String(localized: .roomEditPosition(1, -2, 0)) == "Place: east 1, north -2, level 0")
    }

    @Test func aTranslucentPixelIsWeighedAsTheColourItShows() {
        // Red-first and premultiplied: half white is 0x80 in each channel, which is white, not grey
        #expect(MapPixels.argb(0x8080_8080) == 0x80FF_FFFF)
        #expect(MapPixels.argb(0x8000_0080) == 0x80FF_0000)
        #expect(MapPixels.argb(0xFF40_0000) == 0xFF00_0040)
        #expect(MapPixels.argb(0) == 0)
    }

    @MainActor
    @Test func theTextShownBehindTheMapWhileItsFirstFrameDecodesStillCutsItOut() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let png = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 80), format: format).pngData { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 80))
            UIColor.white.setFill()
            context.fill(CGRect(x: 30, y: 20, width: 40, height: 40))
        }
        let model = AppMapModel(engine: FakeEngine())
        model.onFrame(MapFrame(png: png, size: Size(width: 100, height: 80)))
        model.textBehind = true
        let clock = ContinuousClock()
        let until = clock.now + .seconds(5)
        while model.ground == nil && clock.now < until { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.ground != nil)
        #expect(model.shownImage != nil)
    }

    @Test func theMapButtonIsReadAsMap() {
        #expect(String(localized: .appMapShow) == "Map")
    }

    @Test func aFoundRoomsPlaceSaysHowFarItIs() {
        #expect(
            String(localized: .roomPlaceSteps("Castle", 12, String(localized: RoomCard.distance(steps: 3))))
                == "Castle · room 12 · 3 steps away")
        #expect(String(localized: RoomCard.distance(steps: -1)) == String(localized: .roomNoWay))
    }

    @MainActor @Test func aWalkTheEngineRefusesSaysSo() {
        let engine = FakeEngine()
        engine.map = FakeMapSession()
        let model = AppMapModel(engine: engine)
        #expect(!model.walk(999_999))
        #expect(model.walks == 0)
        #expect(model.refusal != nil)
    }

    @MainActor @Test func aWalkTheEngineTakesTicksAndClearsTheRefusal() {
        let engine = FakeEngine()
        let session = FakeMapSession()
        engine.map = session
        let model = AppMapModel(engine: engine)
        model.refusal = "earlier"
        // Room 2 is a step from the demo map's player, in room 1
        #expect(model.walk(2, name: "Throne Room"))
        #expect(model.walks == 1)
        #expect(model.refusal == nil)
        #expect(session.walks == [2])
    }
}

/// The profile's session gives the map the game offers to its downloader, which downloads it through the map's own bar
@MainActor
struct MapAutoDownloadSessionTests {
    @Test func aProfileWithNoMapDownloadsTheOfferedOneThroughTheMapsBar() async throws {
        let profile = "MapAutoDownloadSessionTests-\(UUID().uuidString)"
        let store = MapAutoDownloadStore()
        defer { store.forget(profile: profile) }
        let engine = FakeEngine()
        let game = GameSession(name: profile, engine: engine, app: AppSettings(store: MemorySettingsStore()))
        engine.frontend = game
        engine.map = FakeMapSession(map: FakeMap())
        engine.map?.offer(host: "maps.example.org")
        // Asked after the engine's call has returned, on the main actor
        for _ in 0..<100 where game.mapAutoDownload.notice == nil { await Task.yield() }
        #expect(game.mapAutoDownload.notice?.host == "maps.example.org")
        #expect(game.mapModel.download.running, "the player's own button waits on it: one bar for both")
        #expect(!game.mapModel.download.canDownload)
        #expect(store.decided(profile: profile))
        engine.map?.endDownload(loaded: nil, error: "no route to host")
        #expect(game.mapAutoDownload.notice?.ending == .failed(reason: "no route to host"))
    }
}

/// A mouse wheel on the app's map
@MainActor
struct MapWheelModelTests {
    @Test func aNotchAwayFromThePlayerZoomsTheShownMapInAboutThePointer() async throws {
        let engine = FakeEngine()
        let game = GameSession(name: "Fake", engine: engine, app: AppSettings(store: MemorySettingsStore()))
        engine.frontend = game
        engine.map = FakeMapSession(map: .demo)
        game.mapModel.ask(size: CGSize(width: 400, height: 300), scale: 1)
        let clock = ContinuousClock()
        let until = clock.now + .seconds(5)
        while game.mapModel.mover.view == nil && clock.now < until { try await Task.sleep(for: .milliseconds(20)) }
        try #require(game.mapModel.mover.view != nil)
        let middle = MapPoint(200, 150)
        game.mapModel.wheel(notches: -1, control: false, at: MapPoint(100, 100), centre: middle)
        #expect(abs(game.mapModel.mover.shift.scale - 1.07) < 1e-6)
        #expect(game.mapModel.refusal == nil)
        game.mapModel.wheel(notches: 0, control: true, at: MapPoint(100, 100), centre: middle)
        #expect(abs(game.mapModel.mover.shift.scale - 1.07) < 1e-6, "no turn, no zoom")
    }
}

/// A tap whose second touch zooms the map
@MainActor
struct MapFirstTapTests {
    @Test func itsRoomIsPickedBeforeTheMapMovesAndShownOrLinkedOnceItHas() async throws {
        let engine = FakeEngine()
        let game = GameSession(name: "Fake", engine: engine, app: AppSettings(store: MemorySettingsStore()))
        engine.frontend = game
        engine.map = FakeMapSession(map: .demo)
        try engine.setMapViewOnly(false)
        let model = game.mapModel
        model.ask(size: CGSize(width: 400, height: 300), scale: 1)
        let clock = ContinuousClock()
        let until = clock.now + .seconds(5)
        while model.mover.view == nil && clock.now < until { try await Task.sleep(for: .milliseconds(20)) }
        let place = try #require(model.mover.view?.rooms.first { $0.id == 2 })
        let at = model.mover.shown(place)

        var press = model.press(at: at, reach: 1)
        #expect(press.room == 2 && press.refusal == nil)
        #expect(model.rooms.room == nil, "its card would move the map under the finger")
        let middle = MapPoint(200, 150)
        model.run(repeating: true) { () throws(EngineRefusal) in
            try model.mover.move(dx: 0, dy: 0, zoom: 2, about: middle, middle: middle)
        }
        press.refusal = "busy"
        model.show(press)
        #expect(model.rooms.room?.id == 2)
        #expect(model.refusal == "busy", "why the engine refused the tap outlives the zoom")
        let none = model.press(at: MapPoint(1, 1), reach: 1)
        #expect(none.room == nil)
        model.show(none)
        #expect(model.rooms.room == nil, "a tap on no room closes the one shown")

        model.rooms.pickExitRoom(MapRooms.ExitLink(room: 1, direction: "w", bothWays: false))
        model.show(none)
        #expect(model.rooms.linking != nil, "still waits for a room")
        model.show(press)
        #expect(model.rooms.linking == nil)
        #expect(engine.map?.map.rooms[1]?.exits["w"] == 2)
    }
}

/// The profile's session gives a script's mapper window's frames to the mapper's own map, apart from the app's
@MainActor
struct ScriptMapperSessionTests {
    @Test func theMapperWindowsFramesReachTheMappersMapAndTheAppsMapItsOwn() async throws {
        let engine = FakeEngine()
        let game = GameSession(name: "Fake", engine: engine, app: AppSettings(store: MemorySettingsStore()))
        engine.frontend = game
        engine.map = FakeMapSession(map: .demo)
        game.mapModel.ask(size: CGSize(width: 400, height: 100), scale: 1)
        engine.map?.showMapper(Size(width: 300, height: 200))
        try await waitUntil { game.mapperModel.image != nil && game.mapModel.image != nil }
        #expect(game.mapperModel.frame?.size == Size(width: 300, height: 200))
        #expect(game.mapModel.frame?.size == Size(width: 400, height: 100))
        game.mapperModel.windowSize = Size(width: 300, height: 200)
        #expect(game.mapperModel.shownImage != nil)

        engine.map?.showMapper(nil)
        try await waitUntil { game.mapperModel.frame == nil }
        #expect(game.mapperModel.shownImage == nil, "a hidden mapper's map goes with it")
        #expect(game.mapModel.frame?.size == Size(width: 400, height: 100))
    }

    private func waitUntil(_ done: @MainActor () -> Bool) async throws {
        let clock = ContinuousClock()
        let until = clock.now + .seconds(5)
        while !done() && clock.now < until { try await Task.sleep(for: .milliseconds(20)) }
    }
}

/// How a map file ended, over the map
@MainActor
struct MapTransferNoticeTests {
    @Test func aLoadsLineGoesByItselfAndAFailuresStays() async throws {
        let engine = FakeEngine()
        let game = GameSession(name: "Fake", engine: engine, app: AppSettings(store: MemorySettingsStore()))
        engine.frontend = game
        engine.map = FakeMapSession(map: .demo)
        let model = game.mapModel
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: MapTransfers(model: model))
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        func load(_ contents: String) async throws {
            let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
            try Data(contents.utf8).write(to: file)
            try #require(model.files.beginLoad())
            model.files.staged(.success(file))
            for _ in 0..<100 where model.files.ended == nil { try await Task.sleep(for: .milliseconds(20)) }
        }
        try await load("{}")
        #expect(model.files.ended?.outcome == .done)
        for _ in 0..<150 where model.files.ended != nil { try await Task.sleep(for: .milliseconds(100)) }
        #expect(model.files.ended == nil, "the map shows it was loaded")

        try await load("")
        try await Task.sleep(for: .seconds(7))
        #expect(model.files.ended?.outcome == .failed(.engine("the file is empty")))
    }
}
