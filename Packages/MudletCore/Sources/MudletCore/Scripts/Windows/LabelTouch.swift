/// A finger's or a mouse's touches on a label as the pointer events Mudlet's TLabel is sent, as Android's
/// `labelGestures` (ScriptLabel.kt) gives them: a tap is the left button's press and release, and a second one soon
/// after a double click's; a finger held still is the right button, down until it lifts; a drag is the left button held
/// as it moves. A mouse's buttons are its own: the right one's click is the right button's, and the left one held still
/// is no long press.
///
/// In a scroll box that scrolls, a drag the box takes is the box's, and the label hears nothing of it, not even the
/// enter, so that a scroll leaves the engine's hover as it was: `cancelled()` comes for it. One the box has not taken by
/// twice the slop, as along an axis it does not scroll on, is the label's.
///
/// Times are any clock's that only goes forward; points are the label's own pixels (`LabelTouchArea.point`).
public struct LabelTouch: Sendable {
    /// How far a touch moves, in points, before it is a drag: a UIScrollView's
    public static let slop = 10.0
    /// How long a finger is held still for the right button, as UIKit's long press
    public static let longPress = Duration.milliseconds(500)
    /// How soon after a tap the next makes a double click, from one's coming down to the other's, as Android's
    public static let doubleTap = Duration.milliseconds(300)

    private enum Phase { case none, undecided, drag, longPress, rightButton }
    private var phase = Phase.none
    private var start = Point.zero
    private var last = Point.zero
    private var downAt = Duration.zero
    private var lastTap: Duration?
    private var mouse = false
    private var inBox = false

    public init() {}

    /// Whether the touch is the label's alone: what else would take it, as a scroll, no longer may
    public var isTheLabels: Bool { phase == .drag || phase == .longPress || phase == .rightButton }

    /// Whether a touch is down that turns into the right button once held for `longPress`
    public var awaitsLongPress: Bool { phase == .undecided && !mouse }

    /// A touch comes down; `rightButton` for a mouse's
    public mutating func down(
        at point: Point, time: Duration, mouse: Bool = false, rightButton: Bool = false, inBox: Bool = false
    ) -> [PointerEvent] {
        start = point
        last = point
        downAt = time
        self.mouse = mouse
        self.inBox = inBox
        guard !rightButton else {
            phase = .rightButton
            lastTap = nil
            return [event(.enter), event(.press, PointerEvent.rightButton, held: PointerEvent.rightButton)]
        }
        phase = .undecided
        // In a box the label is entered once the touch is known to be its own
        return inBox ? [] : [event(.enter)]
    }

    /// It moves to `point`, `distance` points of the screen from where it came down
    public mutating func moved(to point: Point, distance: Double) -> [PointerEvent] {
        switch phase {
        case .undecided:
            guard distance > (inBox ? 2 : 1) * Self.slop else { return [] }
            phase = .drag
            lastTap = nil
            let pressed = entered + [event(.press, PointerEvent.leftButton, held: PointerEvent.leftButton)]
            last = point
            return pressed + [event(.move, held: PointerEvent.leftButton)]
        case .drag:
            guard point != last else { return [] }
            last = point
            return [event(.move, held: PointerEvent.leftButton)]
        case .none, .longPress, .rightButton:
            return []
        }
    }

    /// It has been held still for `longPress`
    public mutating func held() -> [PointerEvent] {
        guard awaitsLongPress else { return [] }
        phase = .longPress
        lastTap = nil
        return entered + [event(.press, PointerEvent.rightButton, held: PointerEvent.rightButton)]
    }

    /// It lifts
    public mutating func up() -> [PointerEvent] {
        defer { phase = .none }
        guard phase == .undecided else { return released }
        let second = lastTap.map { downAt - $0 <= Self.doubleTap } ?? false
        lastTap = second ? nil : downAt
        return entered + [
            event(second ? .doubleClick : .press, PointerEvent.leftButton, held: PointerEvent.leftButton),
            event(.release, PointerEvent.leftButton),
        ]
    }

    /// It is taken away, by the scroll box or the system: a button that is down is let go
    public mutating func cancelled() -> [PointerEvent] {
        defer { phase = .none }
        lastTap = nil
        return released
    }

    private var released: [PointerEvent] {
        switch phase {
        case .drag: [event(.release, PointerEvent.leftButton)]
        case .longPress, .rightButton: [event(.release, PointerEvent.rightButton)]
        case .none, .undecided: []
        }
    }

    private var entered: [PointerEvent] { inBox ? [event(.enter)] : [] }

    // The right button's stays where it came down, as Android's; a drag's is where it has got to
    private func event(_ kind: PointerEvent.Kind, _ button: Int = 0, held: Int = 0) -> PointerEvent {
        PointerEvent(kind: kind, position: phase == .drag ? last : start, button: button, buttons: held)
    }
}

/// Where a label placed on the screen takes touches, and which of its own pixels each is on
public struct LabelTouchArea: Sendable, Hashable {
    /// The least a clickable label's touches reach across and down, in points, as the HIG asks
    public static let least = 44.0

    /// From the top left of the label's visible part (`PlacedWindow.rect`): that part, grown about its middle to `least`
    /// for a clickable one
    public let rect: LayoutRect
    private let placed: PlacedWindow

    public init(_ placed: PlacedWindow, clickable: Bool) {
        self.placed = placed
        let w = clickable ? max(placed.rect.w, Self.least) : placed.rect.w
        let h = clickable ? max(placed.rect.h, Self.least) : placed.rect.h
        rect = LayoutRect((placed.rect.w - w) / 2, (placed.rect.h - h) / 2, w, h)
    }

    /// The label's pixel at x and y points from the top left of its visible part, inside it as the engine requires
    public func point(_ x: Double, _ y: Double) -> Point {
        let size = placed.window.geometry
        func pixel(_ at: Double, _ shown: Double, _ whole: Double, _ pixels: Int) -> Double {
            guard whole > 0 else { return 0 }
            return min(max((shown + at) * Double(pixels) / whole, 0), Double(max(pixels - 1, 0)))
        }
        return Point(
            x: pixel(x, placed.rect.x - placed.full.x, placed.full.w, size.width),
            y: pixel(y, placed.rect.y - placed.full.y, placed.full.h, size.height))
    }
}
