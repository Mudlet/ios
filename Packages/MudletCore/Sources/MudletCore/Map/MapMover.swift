import Foundation
import Observation

/// The moves by touch of one map, target: MapMoves, as the screen draws it, sent to the engine as IEngine.moveMap
@MainActor
@Observable
public final class MapMover {
    /// A drag sends at most one moveMap this often: the engine draws a frame for each, and what the finger did
    /// meanwhile is shown at once anyway
    public static let sendInterval = 0.05

    public let target: MapTarget
    @ObservationIgnored private let engine: any IEngine
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private var moves = MapMoves()
    @ObservationIgnored private var lastSent = -Double.infinity
    /// Counts the moves the engine took, so a caller can tell whether a move reached it or waits to be sent
    @ObservationIgnored public private(set) var sent = 0

    /// How the last frame is drawn, moved by what the engine has not drawn yet
    public private(set) var shift = MapShift.none
    /// What the last frame laid out; nil while it showed no area, or none came
    public private(set) var view: MapViewInfo?
    /// Whether the map follows the player, once what is shown is drawn
    public private(set) var following = true

    /// now: the time in seconds, of any origin, that sendInterval is counted by
    public init(target: MapTarget, engine: any IEngine, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.target = target
        self.engine = engine
        self.now = now
    }

    /// A new frame of this map, with its view
    public func onFrame(_ view: MapViewInfo?) {
        moves.onFrame(view)
        sync()
    }

    /// What is not drawn yet is not shown either: the engine has none of it, as a new one
    public func clear() {
        moves.clear()
        sync()
    }

    /// As MapMoves.move, sending what was moved unless a move went a moment ago, or anyway with now. A refusal of it
    /// leaves the map as the engine last drew it. False while there is no view to move.
    @discardableResult
    public func move(dx: Double, dy: Double, zoom: Double, about: MapPoint, middle: MapPoint, now sendNow: Bool = false) throws(EngineRefusal) -> Bool {
        guard moves.move(dx: dx, dy: dy, zoom: zoom, about: about, middle: middle) else { return false }
        if sendNow || now() - lastSent >= Self.sendInterval {
            try flush()
        } else {
            sync()
        }
        return true
    }

    /// Sends what was moved and not yet sent, as one moveMap; a refusal of it leaves the map as the engine last drew it.
    /// False when there was nothing to send.
    @discardableResult
    public func flush() throws(EngineRefusal) -> Bool {
        defer { sync() }
        guard let move = moves.flush() else { return false }
        lastSent = now()
        do {
            try engine.moveMap(target, pan: Point(x: move.dx, y: move.dy), zoom: move.zoom, about: Point(x: move.about.x, y: move.about.y), seq: move.seq)
        } catch {
            moves.clear()
            throw error
        }
        sent += 1
        return true
    }

    /// The map centred on the player, following them again
    public func followPlayer() throws(EngineRefusal) {
        moves.clear()
        sync()
        try engine.followPlayer(target)
    }

    /// As MapMoves.roomAt
    public func roomAt(_ at: MapPoint, reach: Double) -> MapRoomPlace? { moves.roomAt(at, reach: reach) }

    /// As MapMoves.roomsMoved
    public func roomsMoved(from: MapPoint, to: MapPoint) -> (east: Int, north: Int)? { moves.roomsMoved(from: from, to: to) }

    /// As MapMoves.shown
    public func shown(_ room: MapRoomPlace) -> MapPoint { moves.shown(room) }

    private func sync() {
        if shift != moves.shift { shift = moves.shift }
        if view != moves.view { view = moves.view }
        if following != moves.following { following = moves.following }
    }
}
