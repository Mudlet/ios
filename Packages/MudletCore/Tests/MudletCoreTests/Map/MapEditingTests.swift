import Testing
@testable import MudletCore

/// Editing a room by touch: the compass of ways, the edits it sends
struct MapEditingTests {
    let kitchen = RoomDetails(id: 3, name: "Kitchen", areaId: 1, area: "Castle", x: 1, y: 0, z: 0, symbol: "K", env: 1, color: "#808080", weight: 1)

    @Test func everyPlaceWayMovesARoomOnePlaceAndInAndOutNone() {
        let ways = MapEditing.placeWays.flatMap { $0 }.compactMap { $0 }
        #expect(ways.count == 10)
        for way in ways {
            let step = MapEditing.step(way)
            #expect(step != nil, "\(way)")
            if let step { #expect(abs(step.east) + abs(step.north) + abs(step.up) >= 1, "\(way)") }
        }
        #expect(MapEditing.moved(kitchen, way: "ne") == RoomEdit.Position(x: 2, y: 1, z: 0))
        #expect(MapEditing.moved(kitchen, way: "down") == RoomEdit.Position(x: 1, y: 0, z: -1))
        #expect(MapEditing.moved(kitchen, way: "in") == nil)
        #expect(MapEditing.exitWays.last == ["in", nil, "out"])
        #expect(MapEditing.dragged(kitchen, east: -2, north: 3) == RoomEdit.Position(x: -1, y: 3, z: 0))
    }

    @Test func theDetailsSendOnlyWhatChanged() {
        #expect(MapEditing.details(of: kitchen, name: "Kitchen", symbol: "K", env: 1, weight: 1, locked: false) == nil)
        #expect(MapEditing.details(of: kitchen, name: "Pantry", symbol: "K", env: 1, weight: 1, locked: false) == RoomEdit(name: "Pantry"))
        #expect(MapEditing.details(of: kitchen, name: "Kitchen", symbol: "", env: 2, weight: 5, locked: true) == RoomEdit(symbol: "", env: 2, weight: 5, locked: true))
        // A weight that is no weight sends none
        #expect(MapEditing.details(of: kitchen, name: "Kitchen", symbol: "K", env: 1, weight: 0, locked: false) == nil)
        #expect(MapEditing.details(of: kitchen, name: "Kitchen", symbol: "K", env: 1, weight: nil, locked: true) == RoomEdit(locked: true))
    }

    @Test func theRoomsOwnColourLeadsWhereTheMapsListLacksIt() {
        let listed = [MapEnvInfo(env: 2, color: "#c0a000")]
        #expect(MapEditing.envs(listed, for: kitchen) == [MapEnvInfo(env: 1, color: "#808080"), MapEnvInfo(env: 2, color: "#c0a000")])
        #expect(MapEditing.envs([MapEnvInfo(env: 1, color: "#808080")], for: kitchen).count == 1)
        var plain = kitchen
        plain.color = ""
        #expect(MapEditing.envs(listed, for: plain) == listed)
    }

    @Test func anExitsRoomIsANumberOrPartOfAName() {
        #expect(MapEditing.roomNumber(" 42 ") == 42)
        #expect(MapEditing.roomNumber("0") == nil)
        #expect(MapEditing.roomNumber("-3") == nil)
        #expect(MapEditing.roomNumber("hall") == nil)
        #expect(MapEditing.roomNumber("٤٢") == nil)
        #expect(MapEditing.searchesByName("hall"))
        #expect(MapEditing.searchesByName("room 4"))
        #expect(!MapEditing.searchesByName("42"))
        #expect(!MapEditing.searchesByName("  "))
    }
}
