import Foundation

/// What editing a room of the map by touch needs to know of the ways a room goes, and what it sends
public enum MapEditing {
    /// The ways a room is moved or added towards, as on a compass, then up and down; nil leaves a cell empty
    public static let placeWays: [[String?]] = [
        ["nw", "n", "ne"],
        ["w", nil, "e"],
        ["sw", "s", "se"],
        ["up", nil, "down"],
    ]

    /// An exit can also lead in or out, which have no place on the map
    public static let exitWays: [[String?]] = placeWays + [["in", nil, "out"]]

    /// How far a room one place the way goes moves: east, north and up, as the map counts them; nil for in, out and a
    /// special exit
    public static func step(_ way: String) -> (east: Int, north: Int, up: Int)? {
        switch way {
        case "n": (0, 1, 0)
        case "ne": (1, 1, 0)
        case "e": (1, 0, 0)
        case "se": (1, -1, 0)
        case "s": (0, -1, 0)
        case "sw": (-1, -1, 0)
        case "w": (-1, 0, 0)
        case "nw": (-1, 1, 0)
        case "up": (0, 0, 1)
        case "down": (0, 0, -1)
        default: nil
        }
    }

    /// Where room goes moved one place the way goes; nil where the way has no place
    public static func moved(_ room: RoomDetails, way: String) -> RoomEdit.Position? {
        step(way).map { RoomEdit.Position(x: room.x + $0.east, y: room.y + $0.north, z: room.z + $0.up) }
    }

    /// Where room goes dragged east and north by whole places on its level
    public static func dragged(_ room: RoomDetails, east: Int, north: Int) -> RoomEdit.Position {
        RoomEdit.Position(x: room.x + east, y: room.y + north, z: room.z)
    }

    /// The edit of room's details that sends only what the player changed, as one editRoom; nil where nothing changed.
    /// A weight below 1 is no weight, which the details' Save waits for.
    public static func details(of room: RoomDetails, name: String, symbol: String, env: Int, weight: Int?, locked: Bool) -> RoomEdit? {
        let edit = RoomEdit(
            name: name == room.name ? nil : name,
            symbol: symbol == room.symbol ? nil : symbol,
            env: env == room.env ? nil : env,
            weight: weight.flatMap { $0 >= 1 && $0 != room.weight ? $0 : nil },
            locked: locked == room.locked ? nil : locked
        )
        return edit == RoomEdit() ? nil : edit
    }

    /// The environments the details offer: the map's, led by the room's own where the list lacks it, as one of the
    /// profile's first sixteen does
    public static func envs(_ listed: [MapEnvInfo], for room: RoomDetails) -> [MapEnvInfo] {
        guard !room.color.isEmpty, !listed.contains(where: { $0.env == room.env }) else { return listed }
        return [MapEnvInfo(env: room.env, color: room.color)] + listed
    }

    /// The room an exit is led to, typed as its number: nil for anything but a whole number above 0
    public static func roomNumber(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.allSatisfy(\.isASCII), let number = Int(trimmed), number > 0 else { return nil }
        return number
    }

    /// Whether what is typed for an exit's room is part of a name to search for, rather than a number
    public static func searchesByName(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && !trimmed.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
