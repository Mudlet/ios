import Testing
@testable import MudletCore

/// The room search's results: the text found marked, and the areas to filter them by
struct RoomSearchTests {
    func offsets(_ name: String, _ text: String) -> Range<Int>? {
        RoomSearch.matchRange(name: name, text: text).map {
            name.distance(from: name.startIndex, to: $0.lowerBound)..<name.distance(from: name.startIndex, to: $0.upperBound)
        }
    }

    @Test func theMatchIsFoundIgnoringCase() {
        #expect(offsets("Great Hall", "hall") == 6..<10)
        #expect(offsets("Great Hall", "GREAT") == 0..<5)
        #expect(offsets("Great Hall", "kitchen") == nil)
        // Found by its id, which its name does not hold
        #expect(offsets("Great Hall", "12") == nil)
        #expect(offsets("Great Hall", "") == nil)
    }

    @Test func theAreasAreInTheOrderOfTheirBestRoomAndOnlyWhenThereAreEnough() {
        let rooms = [
            RoomMatch(id: 3, name: "Hallway", areaId: 1, area: "Keep"),
            RoomMatch(id: 9, name: "Hall of Fame", areaId: 2, area: "Town"),
            RoomMatch(id: 1, name: "Great Hall", areaId: 1, area: "Keep"),
            RoomMatch(id: 5, name: "Hall pond", areaId: 3, area: "Garden"),
        ]
        #expect(RoomSearch.roomAreas(rooms, least: 3) == [MapAreaInfo(id: 1, name: "Keep"), MapAreaInfo(id: 2, name: "Town"), MapAreaInfo(id: 3, name: "Garden")])
        #expect(RoomSearch.roomAreas(rooms, least: 4) == [])
        #expect(RoomSearch.roomAreas([], least: 1) == [])
    }
}
