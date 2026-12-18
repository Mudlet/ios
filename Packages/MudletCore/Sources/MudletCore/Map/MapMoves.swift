import Foundation

/// How a map frame is shown moved, until a frame that draws the move comes: each point p of the frame at scale p plus
/// (x, y), in the frame's pixels
public struct MapShift: Sendable, Hashable {
    public var scale: Double
    public var x: Double
    public var y: Double

    public init(scale: Double, x: Double, y: Double) {
        self.scale = scale
        self.x = x
        self.y = y
    }

    public static let none = MapShift(scale: 1, x: 0, y: 0)

    /// A pan by dx, dy, then a zoom by zoom about about: what IEngine.moveMap asks
    public static func of(dx: Double, dy: Double, zoom: Double, about: MapPoint) -> MapShift {
        MapShift(scale: zoom, x: zoom * (dx - about.x) + about.x, y: zoom * (dy - about.y) + about.y)
    }

    public func apply(_ p: MapPoint) -> MapPoint { MapPoint(scale * p.x + x, scale * p.y + y) }

    public func invert(_ p: MapPoint) -> MapPoint { MapPoint((p.x - x) / scale, (p.y - y) / scale) }

    /// This, then next
    public func then(_ next: MapShift) -> MapShift {
        MapShift(scale: scale * next.scale, x: next.scale * x + next.x, y: next.scale * y + next.y)
    }
}

/// An IEngine.moveMap to make
public struct MapMove: Sendable, Hashable {
    public var seq: Int64
    public var dx: Double
    public var dy: Double
    public var zoom: Double
    public var about: MapPoint

    public init(seq: Int64, dx: Double, dy: Double, zoom: Double, about: MapPoint) {
        self.seq = seq
        self.dx = dx
        self.dy = dy
        self.zoom = zoom
        self.about = about
    }
}

/// A map's moves by touch: what the player's drags and pinches moved the map by since its last frame, shown at once as
/// shift of that frame, and sent as IEngine.moveMap with flush(). The engine draws the moves in order and each frame
/// says the last it drew (MapViewInfo.moved), so onFrame drops those and keeps showing the rest. The zoom is kept
/// within the frame's bounds as the engine keeps it, so what is shown is what it will draw.
public struct MapMoves: Sendable {
    // Sent and not yet drawn, oldest first, each with the shift it makes
    private var sent: [(seq: Int64, shift: MapShift)] = []

    // Moved since the last flush: one move, as many touches make, about the last point they were about
    private var unsent = MapShift.none
    private var unsentAbout = MapPoint(0, 0)
    private var unsentLeavesPlayer = false
    private var sentLeavesPlayer = false
    private var nextSeq: Int64 = 1

    /// What the last frame laid out; nil while it showed no area, which cannot be moved
    public private(set) var view: MapViewInfo?

    public init() {}

    /// How the last frame is shown: moved by what was sent and not yet drawn, and what is not sent yet
    public var shift: MapShift { sent.reduce(MapShift.none) { $0.then($1.shift) }.then(unsent) }

    /// Whether the map follows the player once the moves shown are drawn: not after a pan or a zoom off the middle
    public var following: Bool { (view?.following ?? true) && !sentLeavesPlayer && !unsentLeavesPlayer }

    /// Whether there are moves not yet flushed
    public var pending: Bool { unsent != .none }

    /// A new frame, which laid out view and drew the moves up to its MapViewInfo.moved; one with none drops them all
    public mutating func onFrame(_ view: MapViewInfo?) {
        self.view = view
        guard let view else {
            clear()
            return
        }
        sent.removeAll { $0.seq <= view.moved }
        // Counted on from an earlier UI's moves, which the engine still says it drew, so this one's are told apart
        if view.moved >= nextSeq { nextSeq = view.moved + 1 }
        // What is drawn now says whether the map follows; what is still to be drawn moved it off the player if it did
        // then, which the engine says in a later frame
        if sent.isEmpty { sentLeavesPlayer = false }
    }

    /// The engine refused a move, or the map was centred on the player: what was not drawn is not shown either
    public mutating func clear() {
        sent.removeAll()
        unsent = .none
        sentLeavesPlayer = false
        unsentLeavesPlayer = false
    }

    /// The map shown moved by dx, dy of the frame's pixels, then zoomed by zoom about about, a point of the map as
    /// shown, whose middle is middle: the zoom kept within the frame's bounds. False while there is no view to move.
    @discardableResult
    public mutating func move(dx: Double, dy: Double, zoom: Double, about: MapPoint, middle: MapPoint) -> Bool {
        guard let view else { return false }
        guard dx.isFinite, dy.isFinite, zoom > 0, zoom.isFinite else { return false }
        // Rooms across, as the engine counts the zoom, once what is shown is drawn
        let zoomNow = view.zoom / shift.scale
        let most = max(view.maxZoom, zoomNow)
        let across = min(max(zoomNow / zoom, view.minZoom), most)
        let candidate = zoomNow / across
        let kept = candidate.isFinite && candidate > 0 ? candidate : 1
        unsent = unsent.then(.of(dx: dx, dy: dy, zoom: kept, about: about))
        unsentAbout = about
        if dx != 0 || dy != 0 || (kept != 1 && about != middle) { unsentLeavesPlayer = true }
        return true
    }

    /// What was moved since the last flush, as one IEngine.moveMap; nil for nothing
    public mutating func flush() -> MapMove? {
        guard unsent != .none, view != nil else { return nil }
        let shift = unsent
        let about = unsentAbout
        let move = MapMove(
            seq: nextSeq,
            dx: (shift.x - about.x) / shift.scale + about.x,
            dy: (shift.y - about.y) / shift.scale + about.y,
            zoom: shift.scale,
            about: about
        )
        nextSeq += 1
        sent.append((move.seq, shift))
        sentLeavesPlayer = sentLeavesPlayer || unsentLeavesPlayer
        unsent = .none
        unsentLeavesPlayer = false
        return move
    }

    /// The room the last frame drew nearest at, a point of the map as shown, within reach of it in the map's pixels as
    /// shown, or within its own cell; nil for none
    public func roomAt(_ at: MapPoint, reach: Double) -> MapRoomPlace? {
        guard let view else { return nil }
        let shift = shift
        let point = shift.invert(at)
        let within = max(reach / shift.scale, view.roomSize / 2)
        return view.rooms
            .map { ($0, hypot($0.position.x - point.x, $0.position.y - point.y)) }
            .filter { $0.1 <= within }
            .min { $0.1 < $1.1 }?.0
    }

    /// How many rooms east and north a drag from from to to, points of the map as shown, moves a room, to the nearest
    /// whole room by the last frame's cell as shown; nil with no view, or for a drag of less than half a room each way
    public func roomsMoved(from: MapPoint, to: MapPoint) -> (east: Int, north: Int)? {
        guard let view else { return nil }
        let cell = view.roomSize * shift.scale
        guard cell > 0 else { return nil }
        // Halves up, as Android rounds them, not away from zero
        let east = Int(((to.x - from.x) / cell + 0.5).rounded(.down))
        // The frame's y goes down, the map's north up
        let north = Int(((from.y - to.y) / cell + 0.5).rounded(.down))
        return east != 0 || north != 0 ? (east, north) : nil
    }

    /// Where room, of the last frame, is on the map as shown
    public func shown(_ room: MapRoomPlace) -> MapPoint { shift.apply(MapPoint(room.position.x, room.position.y)) }
}
