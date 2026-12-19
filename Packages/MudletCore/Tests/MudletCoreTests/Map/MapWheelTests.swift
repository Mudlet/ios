import Foundation
import Testing
@testable import MudletCore

/// A mouse wheel or trackpad on the map, as desktop's map takes it
struct MapWheelTests {
    @Test func aNotchAwayZoomsTheMapInBySevenPercentAndControlFiveNotches() {
        #expect(abs(MapWheel.zoom(notches: -1, control: false) - 1.07) < 1e-9)
        #expect(abs(MapWheel.zoom(notches: 1, control: false) - 1 / 1.07) < 1e-9)
        #expect(abs(MapWheel.zoom(notches: -1, control: true) - pow(1.07, 5)) < 1e-9)
        #expect(MapWheel.zoom(notches: 0, control: false) == 1)
    }

    @Test func theEngineIsToldOfTheTurnInEighthsOfADegreeAwayFromThePlayer() {
        #expect(MapWheel.wheelY(notches: -1, control: false) == 120)
        #expect(MapWheel.wheelY(notches: 2, control: false) == -240)
        #expect(MapWheel.wheelY(notches: 0.1, control: false) == -12)
        #expect(MapWheel.wheelY(notches: -1, control: true) == 600)
    }

    @Test func aMousesScrollTowardThePlayerIsNotchesTowardThem() {
        #expect(MapWheel.notches(scrolledY: -MapWheel.pointsANotch) == 1)
        #expect(MapWheel.notches(scrolledY: MapWheel.pointsANotch * 2) == -2)
        #expect(MapWheel.notches(scrolledY: 0) == 0)
    }
}
