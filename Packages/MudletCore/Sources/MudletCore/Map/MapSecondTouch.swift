import Foundation

/// Tells a touch on a map that comes soon after a tap and near it, as Android's map does: lifted where it is it makes
/// the double tap that walks, and dragged it zooms the map about where it went down, in as it goes down. Positions are
/// in points, times in seconds.
public struct MapSecondTouch: Sendable {
    /// How long after a tap's lift a touch is its second: what UIKit's double tap allows
    public static let within = 0.35
    /// A touch further than this from the tap is one of its own, as Android's double-tap slop has it
    static let reach = 100.0
    /// A drag this far down zooms in by e, and up as far out
    static let distance = 100.0

    private let within: Double
    private var touch: Point?
    private var tap: (at: Point, time: Double)?

    /// Whether the touch under way, or the last one, is a tap's second
    public private(set) var isSecond = false
    /// Whether that touch has zoomed the map, and so is no tap
    public private(set) var zoomed = false

    public init(within: Double = Self.within) { self.within = within }

    /// Whether at is where another touch than the one under way went down: a drag's every move gives where it began
    public func isNew(_ at: Point) -> Bool { touch != at }

    /// A finger went down. Told again of the same touch it changes nothing.
    public mutating func down(_ at: Point, time: Double) {
        guard isNew(at) else { return }
        touch = at
        zoomed = false
        isSecond = tap.map { time - $0.time <= within && hypot(at.x - $0.at.x, at.y - $0.at.y) <= Self.reach } ?? false
        tap = nil
    }

    /// The finger lifted, after a tap or not: a second touch's tap has done its double tap, and starts none
    public mutating func up(time: Double, tapped: Bool) {
        if let touch, tapped, !isSecond { tap = (touch, time) }
        touch = nil
    }

    /// The second touch zooms the map by its drag
    public mutating func zooms() { zoomed = true }

    /// What a drag of points down, or up below 0, scales the map by
    public static func zoom(draggedDown points: Double) -> Double { exp(points / distance) }
}
