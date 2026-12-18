import MudletCore
import SwiftUI
import Testing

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
}
