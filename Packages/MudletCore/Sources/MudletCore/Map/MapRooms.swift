import Foundation
import Observation

/// What the player asks of one map, target, about its rooms and areas: the room they picked, shown until closed, the
/// rooms they searched for, the map's areas to switch to, and its levels; and the edits of the map, each of which
/// shows the room it gives. mover's moves not yet drawn are dropped as the map jumps to another level or area. Each
/// call that the engine refuses throws its reason, for the map to show, having closed what the refusal leaves nothing
/// to show for: the room for roomInfo, the search for findRooms. A refused edit leaves the room shown as it was.
@MainActor
@Observable
public final class MapRooms {
    /// What findRooms found for text; more when it found more than it gave
    public struct Search: Sendable, Hashable {
        public var text: String
        public var rooms: [RoomMatch]
        public var more: Bool

        public init(text: String, rooms: [RoomMatch], more: Bool = false) {
            self.text = text
            self.rooms = rooms
            self.more = more
        }
    }

    /// An exit of room to lead the direction way to the room the player taps next (link), bothWays or not
    public struct ExitLink: Sendable, Hashable {
        public var room: Int
        public var direction: String
        public var bothWays: Bool

        public init(room: Int, direction: String, bothWays: Bool) {
            self.room = room
            self.direction = direction
            self.bothWays = bothWays
        }
    }

    public let target: MapTarget
    @ObservationIgnored private let engine: any IEngine
    @ObservationIgnored private let mover: MapMover
    @ObservationIgnored private let later: (@escaping @MainActor () -> Void) -> Void
    /// Whether the engine is not to be asked now, as it would hold the main thread until a map file is done
    @ObservationIgnored public var held: @MainActor () -> Bool = { false }
    @ObservationIgnored private var asksHeld = false
    @ObservationIgnored private var player = 0

    /// The room picked, as the engine last told it; nil while none is
    public private(set) var room: RoomDetails?
    /// The map's areas that have rooms, by name, as the engine last told them; nil until it first does
    public private(set) var areas: [MapAreaInfo]?
    /// The environments a room can be given, by number, as the engine last told them; nil until it first does
    public private(set) var envs: [MapEnvInfo]?
    /// The exit waiting for the player to tap the room it leads to; nil while none is
    public private(set) var linking: ExitLink?
    /// The last room search, until the player closes its results or picks one
    public private(set) var search: Search?
    /// Why the engine refused to show the room again as the player moved, until another room is shown or closed
    public private(set) var refusal: String?

    /// later runs a block on the main thread after the engine has returned to it: onFrame comes from inside the
    /// engine's call to IFrontend, which the engine is not called back from
    public init(target: MapTarget, engine: any IEngine, mover: MapMover, later: @escaping (@escaping @MainActor () -> Void) -> Void = { block in Task { @MainActor in block() } }) {
        self.target = target
        self.engine = engine
        self.mover = mover
        self.later = later
    }

    /// Shows room
    public func ask(_ room: Int) throws(EngineRefusal) {
        try showing { () throws(EngineRefusal) in try engine.roomInfo(room) }
    }

    /// The player closed the room, or picked none
    public func close() {
        room = nil
        linking = nil
        refusal = nil
    }

    /// edit made to room, which shows as it then is
    public func edit(_ room: Int, edit: RoomEdit) throws(EngineRefusal) {
        try edited { () throws(EngineRefusal) in try engine.editRoom(room, edit: edit) }
    }

    /// room's exit direction led to to, or removed for 0, with the exit back too where bothWays
    public func setExit(_ room: Int, direction: String, to: Int, bothWays: Bool) throws(EngineRefusal) {
        try edited { () throws(EngineRefusal) in try engine.setRoomExit(room, direction: direction, to: to, bothWays: bothWays) }
    }

    /// room's exit direction locked or not
    public func lockExit(_ room: Int, direction: String, locked: Bool) throws(EngineRefusal) {
        try edited { () throws(EngineRefusal) in try engine.lockRoomExit(room, direction: direction, locked: locked) }
    }

    /// A new room one place from room the direction way, which shows once made
    public func addRoom(_ room: Int, direction: String) throws(EngineRefusal) {
        try edited { () throws(EngineRefusal) in try engine.addRoom(beside: room, direction: direction) }
    }

    /// room deleted, and no longer shown
    public func delete(_ room: Int) throws(EngineRefusal) {
        try engine.deleteRoom(room)
        close()
    }

    /// The player placed in room; the next frame says so, and the room's steps are asked anew then
    public func placePlayer(_ room: Int) throws(EngineRefusal) {
        try engine.setPlayerRoom(room)
    }

    /// area renamed name, and the room shown asked for again, as its area's name changed
    public func renameArea(_ area: Int, name: String) throws(EngineRefusal) {
        try engine.renameArea(area, name: name)
        if let shown = room { try ask(shown.id) }
    }

    /// Asks for envs anew
    public func askEnvs() throws(EngineRefusal) {
        envs = try engine.mapEnvs()
    }

    /// The next room the player taps is the one exit leads to, unless they cancel it with nil
    public func pickExitRoom(_ exit: ExitLink?) {
        linking = exit
    }

    /// The room the player tapped for linking, which then leads there. False when none waits.
    @discardableResult
    public func link(to: Int) throws(EngineRefusal) -> Bool {
        guard let exit = linking else { return false }
        linking = nil
        try setExit(exit.room, direction: exit.direction, to: to, bothWays: exit.bothWays)
        return true
    }

    /// The player's character walks to room, as a double tap on it does
    public func walk(_ room: Int) throws(EngineRefusal) {
        try engine.walkToRoom(room)
    }

    /// Asks for areas anew, as the map may have changed since
    public func askAreas() throws(EngineRefusal) {
        areas = try engine.mapAreas()
    }

    /// The map showing level, one of its view's levels
    public func showLevel(_ level: Int) throws(EngineRefusal) {
        mover.clear()
        try engine.showMapLevel(target, level: level)
    }

    /// The map showing area, one of areas
    public func showArea(_ area: Int) throws(EngineRefusal) {
        mover.clear()
        try engine.showMapArea(target, area: area)
    }

    /// The rooms whose name holds text, or whose number it is, into search
    public func find(_ text: String) throws(EngineRefusal) {
        do {
            let found = try engine.findRooms(text)
            search = Search(text: text, rooms: found.rooms, more: found.more)
        } catch {
            search = nil
            throw error
        }
    }

    /// The player closed the search's results
    public func closeSearch() {
        search = nil
    }

    /// Centres the map on room and closes the search's results; the field keeps its text to search again
    public func showRoom(_ room: Int) throws(EngineRefusal) {
        closeSearch()
        try engine.showRoom(target, room: room)
    }

    /// A new frame of this map: once the player is in another room the room shown is asked for again, as its steps
    /// changed
    public func onFrame(_ view: MapViewInfo?) {
        guard let now = view?.playerRoom, now != player else { return }
        player = now
        guard room != nil else { return }
        later { [weak self] in
            guard let self, let shown = self.room else { return }
            if held() {
                asksHeld = true
                return
            }
            do throws(EngineRefusal) {
                try self.ask(shown.id)
            } catch {
                self.refusal = error.reason
            }
        }
    }

    /// Asks again for the room shown where a frame's ask was held, as it no longer is
    public func askHeld() {
        guard asksHeld else { return }
        asksHeld = false
        guard let shown = room else { return }
        do throws(EngineRefusal) {
            try ask(shown.id)
        } catch {
            refusal = error.reason
        }
    }

    /// The profile's map may be another: nothing shown of the last is kept
    public func reset() {
        close()
        search = nil
        areas = nil
        envs = nil
        player = 0
    }

    private func showing(_ get: () throws(EngineRefusal) -> RoomDetails) throws(EngineRefusal) {
        do {
            room = try get()
            refusal = nil
        } catch {
            close()
            throw error
        }
    }

    private func edited(_ get: () throws(EngineRefusal) -> RoomDetails) throws(EngineRefusal) {
        room = try get()
        refusal = nil
    }
}
