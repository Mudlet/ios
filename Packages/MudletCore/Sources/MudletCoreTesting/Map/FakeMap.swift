import Foundation
import MudletCore

/// A room of a FakeMap: its place, x east and y north, z its level; its exits by direction ("n" to "out")
public struct FakeRoom: Sendable, Hashable {
    public var id: Int
    public var name: String
    public var area: Int
    public var x: Int
    public var y: Int
    public var z: Int
    public var exits: [String: Int]
    public var lockedExits: Set<String>
    public var symbol: String
    public var env: Int
    public var weight: Int
    public var locked: Bool

    public init(id: Int, name: String, area: Int, x: Int, y: Int, z: Int = 0, exits: [String: Int] = [:], lockedExits: Set<String> = [], symbol: String = "", env: Int = -1, weight: Int = 1, locked: Bool = false) {
        self.id = id
        self.name = name
        self.area = area
        self.x = x
        self.y = y
        self.z = z
        self.exits = exits
        self.lockedExits = lockedExits
        self.symbol = symbol
        self.env = env
        self.weight = weight
        self.locked = locked
    }
}

/// A profile's map without libmudlet: rooms, their exits and areas, and the player's room, with what IEngine asks of
/// a map answered as Mudlet answers it, closely enough for the app's tests and previews
public struct FakeMap: Sendable {
    /// The twelve directions, in Mudlet's order, and where a room one place that way is
    public static let directions = ["n", "ne", "e", "se", "s", "sw", "w", "nw", "up", "down", "in", "out"]
    static let offsets: [String: (Int, Int, Int)] = [
        "n": (0, 1, 0), "ne": (1, 1, 0), "e": (1, 0, 0), "se": (1, -1, 0), "s": (0, -1, 0), "sw": (-1, -1, 0),
        "w": (-1, 0, 0), "nw": (-1, 1, 0), "up": (0, 0, 1), "down": (0, 0, -1),
    ]
    static let reverse = [
        "n": "s", "ne": "sw", "e": "w", "se": "nw", "s": "n", "sw": "ne", "w": "e", "nw": "se", "up": "down",
        "down": "up", "in": "out", "out": "in",
    ]

    public var areas: [Int: String]
    public var rooms: [Int: FakeRoom]
    public var player: Int
    public var envs: [MapEnvInfo]

    public init(areas: [Int: String] = [:], rooms: [FakeRoom] = [], player: Int = 0, envs: [MapEnvInfo] = []) {
        self.areas = areas
        self.rooms = Dictionary(uniqueKeysWithValues: rooms.map { ($0.id, $0) })
        self.player = player
        self.envs = envs
    }

    /// A castle of two levels and its village, for the app's previews and UI tests
    public static let demo = FakeMap(
        areas: [1: "Castle", 2: "Village"],
        rooms: [
            FakeRoom(id: 1, name: "Great Hall", area: 1, x: 0, y: 0, exits: ["n": 2, "e": 3, "s": 5, "up": 4]),
            FakeRoom(id: 2, name: "Throne Room", area: 1, x: 0, y: 1, exits: ["s": 1], env: 2),
            FakeRoom(id: 3, name: "Kitchen", area: 1, x: 1, y: 0, exits: ["w": 1], symbol: "K"),
            FakeRoom(id: 4, name: "Tower Stair", area: 1, x: 0, y: 0, z: 1, exits: ["down": 1]),
            FakeRoom(id: 5, name: "Gatehouse", area: 1, x: 0, y: -1, exits: ["n": 1, "s": 6]),
            FakeRoom(id: 6, name: "Village Square", area: 2, x: 0, y: -2, exits: ["n": 5, "w": 7, "e": 8]),
            FakeRoom(id: 7, name: "Smithy", area: 2, x: -1, y: -2, exits: ["e": 6]),
            FakeRoom(id: 8, name: "Village Inn", area: 2, x: 1, y: -2, exits: ["w": 6, "e": 9], lockedExits: ["e"]),
            FakeRoom(id: 9, name: "Inn Cellar", area: 2, x: 2, y: -2, exits: ["w": 8]),
        ],
        player: 1,
        envs: [MapEnvInfo(env: 1, color: "#808080"), MapEnvInfo(env: 2, color: "#c0a000")]
    )

    /// The fewest exits from the player's room to that room, -1 for no way there; as Mudlet's speedwalk, through no
    /// locked room or exit but the room it starts from
    public func steps(to room: Int) -> Int { path(to: room).map { $0.count - 1 } ?? -1 }

    /// The rooms from the player's to that one, both included; nil for no way there
    public func path(to room: Int) -> [Int]? {
        guard rooms[player] != nil, let target = rooms[room] else { return nil }
        if room == player { return [room] }
        if target.locked { return nil }
        var from: [Int: Int] = [player: player]
        var queue = [player]
        var next = 0
        while next < queue.count {
            let at = queue[next]
            next += 1
            guard let here = rooms[at] else { continue }
            for direction in Self.directions + here.exits.keys.filter({ !Self.directions.contains($0) }).sorted() {
                guard let to = here.exits[direction], !here.lockedExits.contains(direction), from[to] == nil,
                      let there = rooms[to], !there.locked else { continue }
                from[to] = at
                if to == room {
                    var path = [to]
                    var back = to
                    while back != player, let previous = from[back] {
                        back = previous
                        path.insert(back, at: 0)
                    }
                    return path
                }
                queue.append(to)
            }
        }
        return nil
    }

    /// The fewest exits from the player's room to each room there is a way to, as steps(to:) counts them: one walk of
    /// the map for all the rooms a search finds, where steps(to:) walks it again for each
    func stepsToAll() -> [Int: Int] {
        guard rooms[player] != nil else { return [:] }
        var steps = [player: 0]
        var queue = [player]
        var next = 0
        while next < queue.count {
            let at = queue[next]
            next += 1
            guard let here = rooms[at], let far = steps[at] else { continue }
            for (direction, to) in here.exits where steps[to] == nil && !here.lockedExits.contains(direction) {
                guard let there = rooms[to], !there.locked else { continue }
                steps[to] = far + 1
                queue.append(to)
            }
        }
        return steps
    }

    /// As IEngine.findRooms: the name the text, then names that begin with it, then those that hold it, ignoring case,
    /// and the room whose id it is; within each the rooms of the player's area, then the fewest steps, then by name
    /// and id
    public func find(_ text: String) -> RoomList {
        let wanted = text.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return RoomList() }
        let playerArea = rooms[player]?.area
        func rank(_ match: RoomMatch.Match) -> Int {
            switch match {
            case .exact, .id: 0
            case .prefix: 1
            case .contains: 2
            }
        }
        let wantedId = Int(wanted).flatMap { String($0) == wanted ? $0 : nil }
        let wantedLower = wanted.lowercased()
        var found: [RoomMatch] = []
        var steps: [Int: Int]?
        for room in rooms.values {
            let match: RoomMatch.Match?
            if room.id == wantedId {
                match = .id
            } else if room.name.caseInsensitiveCompare(wanted) == .orderedSame {
                match = .exact
            } else if room.name.lowercased().hasPrefix(wantedLower) {
                match = .prefix
            } else if room.name.range(of: wanted, options: .caseInsensitive) != nil {
                match = .contains
            } else {
                match = nil
            }
            guard let match else { continue }
            if steps == nil { steps = stepsToAll() }
            found.append(RoomMatch(id: room.id, name: room.name, areaId: room.area, area: areas[room.area] ?? "", match: match, steps: steps?[room.id] ?? -1))
        }
        found.sort { a, b in
            if rank(a.match) != rank(b.match) { return rank(a.match) < rank(b.match) }
            let aHere = a.areaId == playerArea
            let bHere = b.areaId == playerArea
            if aHere != bHere { return aHere }
            let aSteps = a.steps < 0 ? Int.max : a.steps
            let bSteps = b.steps < 0 ? Int.max : b.steps
            if aSteps != bSteps { return aSteps < bSteps }
            if a.name != b.name { return a.name < b.name }
            return a.id < b.id
        }
        return RoomList(rooms: Array(found.prefix(RoomList.maxRooms)), more: found.count > RoomList.maxRooms)
    }

    /// As IEngine.roomInfo; nil for no such room
    public func details(_ id: Int) -> RoomDetails? {
        guard let room = rooms[id] else { return nil }
        let order = Self.directions + room.exits.keys.filter { !Self.directions.contains($0) }.sorted()
        let exits = order.compactMap { direction in
            room.exits[direction].map {
                RoomExitInfo(direction: direction, to: $0, toName: rooms[$0]?.name ?? "", locked: room.lockedExits.contains(direction))
            }
        }
        let color = envs.first { $0.env == room.env }?.color ?? ""
        return RoomDetails(
            id: id, name: room.name, areaId: room.area, area: areas[room.area] ?? "", x: room.x, y: room.y, z: room.z,
            steps: steps(to: id), exits: exits, symbol: room.symbol, env: room.env, color: color, weight: room.weight,
            locked: room.locked
        )
    }

    /// The areas that have rooms, by name
    public var areaList: [MapAreaInfo] {
        let used = Set(rooms.values.map(\.area))
        return areas.filter { used.contains($0.key) }.map { MapAreaInfo(id: $0.key, name: $0.value) }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }
}
