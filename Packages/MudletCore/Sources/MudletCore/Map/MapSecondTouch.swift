import Foundation

/// Tells a touch on a map that comes soon after a tap and near it, as Android's map does: lifted where it is it makes
/// the double tap that walks, and dragged it zooms the map about where it went down, in as it goes down. Positions are
/// in points, times in seconds.
public struct MapSecondTouch: Sendable {
    /// How long after a tap's lift a touch is its second: what UIKit's double tap allows
    public static let within = 0.35
    /// A touch further than this from the tap is one of its own, as Android's double-tap slop has it
    static let reach = 100.0
    /// A finger that moved this far drags the map, and has not tapped it
    public static let dragDistance = 8.0
    /// A finger down for longer rests on the map, and has not tapped it: UIKit's long press
    static let tapLength = 0.5
    /// A drag this far down zooms in by e, and up as far out
    static let distance = 100.0

    private struct Mark: Sendable {
        var at: Point
        var time: Double
    }

    private let within: Double
    private var touch: Mark?
    /// Where the last touch went down, and when it lifted
    private var lifted: Mark?
    private var tap: Mark?
    private var moved = false

    /// Whether the touch under way, or the last one, is a tap's second
    public private(set) var isSecond = false

    /// Whether that touch zoomed the map, and so is no tap, for the gestures that end after it
    public var zoomed: Bool { isSecond && moved }

    public init(within: Double = Self.within) { self.within = within }

    /// Whether at is where another touch than the one under way went down: a drag's every move gives where it began
    public func isNew(_ at: Point) -> Bool { touch?.at != at }

    /// A finger went down. Told again of the same touch it changes nothing, nor of a quick flick's first move after
    /// its lift, which both come at one time.
    public mutating func down(_ at: Point, time: Double) {
        guard isNew(at) else { return }
        if let lifted, lifted.at == at, time <= lifted.time { return }
        isSecond = tap.map { time - $0.time <= within && hypot(at.x - $0.at.x, at.y - $0.at.y) <= Self.reach } ?? false
        touch = Mark(at: at, time: time)
        tap = nil
        moved = false
    }

    /// The touch dragged or pinched the map, and is no tap wherever it lifts
    public mutating func moves() { moved = true }

    /// The finger lifted at `at`, which may be told before a quick flick's first move. A second touch starts no other: a
    /// third tap is a first again.
    public mutating func up(_ at: Point, time: Double) {
        if let touch, !moved, !isSecond, time - touch.time <= Self.tapLength,
            hypot(at.x - touch.at.x, at.y - touch.at.y) < Self.dragDistance
        {
            tap = Mark(at: touch.at, time: time)
        }
        lifted = touch.map { Mark(at: $0.at, time: time) }
        touch = nil
    }

    /// The touch is over, lifted or taken by the system, which tells of no lift
    public mutating func over() { touch = nil }

    /// What a drag of points down, or up below 0, scales the map by
    public static func zoom(draggedDown points: Double) -> Double { exp(points / distance) }
}
