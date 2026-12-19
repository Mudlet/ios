import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

/// The map's words and colours, as the room card and the map info show them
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
        // A fake with no map refuses the size
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        #expect(model.refusal != nil)
        engine.map = FakeMapSession()
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        let drawn = frontend.events.filter { if case .appMap = $0 { true } else { false } }
        #expect(drawn.count == 1)
    }

    @MainActor @Test func aSizeTakenClearsOnlyTheSizesRefusal() {
        let engine = FakeEngine()
        let model = AppMapModel(engine: engine)
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        #expect(model.refusal != nil)
        engine.map = FakeMapSession()
        model.ask(size: CGSize(width: 320, height: 200), scale: 2)
        #expect(model.refusal == nil)
        model.run { () throws(EngineRefusal) in throw EngineRefusal("busy") }
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        #expect(model.refusal == "busy")
    }

    @MainActor @Test func dismissingARefusedSizeAsksForItAgain() {
        let frontend = RecordingFrontend()
        let engine = FakeEngine(frontend: frontend)
        let model = AppMapModel(engine: engine)
        model.ask(size: CGSize(width: 300, height: 200), scale: 2)
        engine.map = FakeMapSession()
        model.dismissRefusal()
        #expect(frontend.events.contains { if case .appMap = $0 { true } else { false } })
        #expect(model.refusal == nil)
    }

    @MainActor @Test func eachRefusalIsCountedSoTheSameReasonIsToldAgain() {
        let model = AppMapModel(engine: FakeEngine())
        model.run { () throws(EngineRefusal) in throw EngineRefusal("no") }
        model.run { () throws(EngineRefusal) in throw EngineRefusal("no") }
        #expect(model.refusals == 2)
        // A drag's moves refused for the reason shown are not told again, and a move held back goes through leaving it
        model.run(repeating: true) { () throws(EngineRefusal) in throw EngineRefusal("gone") }
        model.run(repeating: true) {}
        model.run(repeating: true) { () throws(EngineRefusal) in throw EngineRefusal("gone") }
        #expect(model.refusals == 3)
        #expect(model.refusal == "gone")
        model.run {}
        #expect(model.refusal == nil)
        // A tap refused between a drag's refusals makes the drag's, for the reason told before, news again
        model.run(repeating: true) { () throws(EngineRefusal) in throw EngineRefusal("gone") }
        model.run { () throws(EngineRefusal) in throw EngineRefusal("busy") }
        let told = model.refusals
        model.run(repeating: true) { () throws(EngineRefusal) in throw EngineRefusal("gone") }
        #expect(model.refusals == told + 1)
    }

    @MainActor @Test func aFoundRoomRefusedIsTold() {
        let engine = FakeEngine()
        engine.map = FakeMapSession()
        let model = AppMapModel(engine: engine)
        model.showFound(999_999)
        #expect(model.refusal != nil)
    }
}
