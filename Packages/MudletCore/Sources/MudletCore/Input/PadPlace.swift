/// Where the movement pad over the text is: x across and y down the room its area leaves it, each from 0, the left or
/// the top edge, to 1, the right or the bottom, left to right whatever the language's direction. A share of that room
/// rather than points, so the pad stays inside the area whatever size it becomes, at the same place in the room left:
/// a rotation, the keyboard, a larger font or a smaller window cannot put it outside.
public struct PadPlace: Sendable, Hashable, CustomStringConvertible {
    public let x: Double
    public let y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = min(max(x, 0), 1)
        self.y = min(max(y, 0), 1)
    }

    /// A move's share of the room: four steps cross it
    public static let step = 0.25

    private static let half = 0.5

    /// The bottom corner of side, where the pad is until the player moves it
    public static func corner(_ side: MovementPadSide) -> PadPlace { PadPlace(side == .left ? 0 : 1, 1) }

    /// The pad's top left corner, for a pad of pad in an area of area; at the area's start where it does not fit
    public func offset(area: Size, pad: Size) -> Point {
        Point(x: (Self.room(area.width, pad.width) * x).rounded(), y: (Self.room(area.height, pad.height) * y).rounded())
    }

    /// Moved dx and dy in an area of area, for a pad of pad, and no further than its edges
    public func dragged(dx: Double, dy: Double, area: Size, pad: Size) -> PadPlace {
        PadPlace(x + Self.share(dx, Self.room(area.width, pad.width)), y + Self.share(dy, Self.room(area.height, pad.height)))
    }

    /// Moved a step of the room, or to a corner
    public func moved(_ move: PadMove) -> PadPlace {
        switch move {
        case .left: PadPlace(x - Self.step, y)
        case .right: PadPlace(x + Self.step, y)
        case .up: PadPlace(x, y - Self.step)
        case .down: PadPlace(x, y + Self.step)
        case .topLeft: PadPlace(0, 0)
        case .topRight: PadPlace(1, 0)
        case .bottomLeft: PadPlace(0, 1)
        case .bottomRight: PadPlace(1, 1)
        }
    }

    /// The half of the area it is in, whose edge its keys keep to; none in the very middle
    public var side: MovementPadSide? {
        x < Self.half ? .left : x > Self.half ? .right : nil
    }

    /// The side a drop or a move here makes "Movement pad side": the half it is in, else current, so that reading it back
    /// through that side (`on`) leaves it where it was put
    public func side(or current: MovementPadSide) -> MovementPadSide { side ?? current }

    /// Whether a pad of pad fits whole in an area of area; one not yet measured does
    public static func fits(area: Size, pad: Size) -> Bool { pad.width <= area.width && pad.height <= area.height }

    /// Mirrored across the middle when it is in the half other than side, as once "Movement pad side" changed
    public func on(_ side: MovementPadSide) -> PadPlace {
        self.side == nil || self.side == side ? self : PadPlace(1 - x, y)
    }

    public var description: String { "PadPlace(\(x), \(y))" }

    private static func room(_ area: Int, _ pad: Int) -> Double { Double(max(area - pad, 0)) }

    private static func share(_ distance: Double, _ room: Double) -> Double { room > 0 ? distance / room : 0 }
}

/// The moves of the pad's move button's list and VoiceOver actions
public enum PadMove: Sendable, Hashable, CaseIterable {
    case left, right, up, down, topLeft, topRight, bottomLeft, bottomRight
}
