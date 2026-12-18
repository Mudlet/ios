import Foundation

/// The room search's results (IEngine.findRooms), as the map's search shows them
public enum RoomSearch {
    /// Where the text searched for is in a found room's name, ignoring case as the engine does, to show it marked; nil
    /// where the name does not hold it, as for a room found by its id
    public static func matchRange(name: String, text: String) -> Range<String.Index>? {
        if text.isEmpty { return nil }
        return name.range(of: text, options: .caseInsensitive)
    }

    /// The areas rooms are in, in the order of each one's first room, so best first as findRooms sorts them; empty
    /// where they are in fewer than least, too few to pick from
    public static func roomAreas(_ rooms: [RoomMatch], least: Int) -> [MapAreaInfo] {
        var seen = Set<Int>()
        let areas = rooms.filter { seen.insert($0.areaId).inserted }.map { MapAreaInfo(id: $0.areaId, name: $0.area) }
        return areas.count < least ? [] : areas
    }
}
