/// The ways out of the player's room the profile's map has, for the Room exits movement pad: the maps' frames say
/// which room the player is in, the app's map's before the mapper window's, and roomInfo of it says its exits, asked
/// only while the pad watches, so that a player with another design asks nothing. onChange has them each time they
/// change: nil while the room is not known (no map drawn, no room for the player, a room the map does not have, or no
/// pad watching).
@MainActor
public final class PlayerExits {
    /// The twelve directions out of the player's room as the map last said, or nil while not known
    public private(set) var exits: Set<MovementKey>?

    private let roomInfo: (Int) throws(EngineRefusal) -> RoomDetails
    private let onChange: (Set<MovementKey>?) -> Void
    private let later: (@escaping @MainActor () -> Void) -> Void
    private var players: [MapTarget: Int] = [:]
    private var room = 0
    private var watchers: Set<AnyHashable> = []
    private var watching: Bool { !watchers.isEmpty }
    private var asking = false

    /// later runs a block on the main thread after the engine has returned to it, where roomInfo is asked: onFrame
    /// comes from inside the engine's call to IFrontend, which the engine is not called back from
    public init(
        roomInfo: @escaping (Int) throws(EngineRefusal) -> RoomDetails, onChange: @escaping (Set<MovementKey>?) -> Void,
        later: @escaping (@escaping @MainActor () -> Void) -> Void = { block in Task { @MainActor in block() } }
    ) {
        self.roomInfo = roomInfo
        self.onChange = onChange
        self.later = later
    }

    /// A new frame of map whose view is view, nil for none
    public func onFrame(_ map: MapTarget, view: MapViewInfo?) {
        let player = view?.playerRoom ?? 0
        players[map] = player > 0 ? player : nil
        let now = players[.app] ?? players[.mapper] ?? 0
        if now == room { return }
        room = now
        if !watching { return }
        // The last room's exits stay until this one's are read, so the pad does not flicker between them
        if room > 0 { askLater() } else { change(nil) }
    }

    /// Whether the Room exits pad that `watcher` names is on the screen and wants the exits. Each pad says so for
    /// itself, as a pad that goes can say so after the one that replaces it has come.
    public func watch(_ on: Bool, by watcher: AnyHashable = 0) {
        let was = watching
        if on { watchers.insert(watcher) } else { watchers.remove(watcher) }
        if watching == was { return }
        if watching && room > 0 { askLater() } else { change(nil) }
    }

    /// A map's edit of a room, as IEngine.editRoom and the exits' calls answer it: the player's room's changes the
    /// exits, and another's may, by an exit made or taken away both ways, so the player's room is asked for again
    public func roomEdited(_ details: RoomDetails) {
        guard watching, room > 0 else { return }
        if details.id == room { change(Self.ways(details)) } else { askLater() }
    }

    // One ask, through later, for every frame, edit and watch until it runs, of the room the player is in then
    private func askLater() {
        if asking { return }
        asking = true
        later { [weak self] in
            guard let self else { return }
            asking = false
            if watching && room > 0 { ask() }
        }
    }

    // A refusal (no such room, no map) leaves the pad its every key, as for a room the map does not know
    private func ask() {
        do {
            change(Self.ways(try roomInfo(room)))
        } catch {
            change(nil)
        }
    }

    /// The Room exits pad's keys for a room with exits: nil for all of them, while the room is not known, or when the
    /// map knows only ways out of it that the pad lacks (diagonals turned off), as it has some way out still
    public nonisolated static func roomKeys(_ exits: Set<MovementKey>?, diagonals: PadDiagonals) -> Set<MovementKey>? {
        guard let exits, exits.isEmpty || exits.contains(where: diagonals.has) else { return nil }
        return exits
    }

    private static func ways(_ details: RoomDetails) -> Set<MovementKey> {
        Set(details.exits.compactMap { MovementKey.ofExit($0.direction) })
    }

    private func change(_ new: Set<MovementKey>?) {
        if new == exits { return }
        exits = new
        onChange(new)
    }
}
