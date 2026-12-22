/// A finger's or a mouse's touches on a label as the pointer events Mudlet's TLabel is sent, as Android's
/// `labelGestures` (ScriptLabel.kt) gives them: a tap is the left button's press and release, and a second one soon
/// after a double click's; a finger held still is the right button, down until it lifts; a drag is the left button held
/// as it moves. A mouse's buttons are its own, each sent as it goes down, as the desktop's: the left one held still is no
/// long press.
///
/// In a scroll box that scrolls, a drag the box takes is the box's, and the label hears nothing of it, not even the
/// enter, so that a scroll leaves the engine's hover as it was: `cancelled()` comes for it. One the box has not taken by
/// twice the slop and a move later, as along an axis it does not scroll on, is the label's: a flick may go as far in one
/// move, the same in which the box takes it.
///
/// Times are any clock's that only goes forward; points are the label's own pixels (`LabelTouchArea.point`).
public struct LabelTouch: Sendable {
    /// How far a touch moves, in points, before it is a drag: a UIScrollView's
    public static let slop = 10.0
    /// How long a finger is held still for the right button, as UIKit's long press
    public static let longPress = Duration.milliseconds(500)
    /// How soon after a tap the next makes a double click, from one's coming down to the other's, as Android's
    public static let doubleTap = Duration.milliseconds(300)
    /// How near it, in points: a label may be a whole compass, tapped here and there
    public static let doubleTapReach = 22.0

    private enum Phase { case none, undecided, drag, longPress, otherButton }
    private var phase = Phase.none
    private var start = Point.zero
    private var last = Point.zero
    private var downAt = Duration.zero
    private var lastTap: (time: Duration, place: Point)?
    private var place = Point.zero
    private var inBox = false
    /// Whether it has moved further than a finger held still does
    private var strayed = false
    private var mouse = false
    /// The buttons down, or to go down: Qt's values
    private var down = PointerEvent.leftButton
    /// What the label is still to be sent before the touch's own events
    private var enters = true

    public init() {}

    /// Whether the touch is the label's alone: what else would take it, as a scroll, no longer may
    public var isTheLabels: Bool { (phase == .drag && strayed) || phase == .longPress || phase == .otherButton }

    /// Whether a touch is down that turns into the right button once held for `longPress`
    public var awaitsLongPress: Bool { phase == .undecided && !mouse && !strayed }

    /// A finger comes down, or a mouse's button, Qt's value of it, at `place` on the screen, in points. `entered` for a mouse the label has been told is over
    /// it, which enters it no second time
    public mutating func down(
        at point: Point, place: Point = .zero, time: Duration, mouse: Bool = false, button: Int = PointerEvent.leftButton,
        inBox: Bool = false, entered: Bool = false
    ) -> [PointerEvent] {
        start = point
        last = point
        downAt = time
        self.place = place
        self.mouse = mouse
        down = button
        self.inBox = inBox
        strayed = false
        enters = !entered
        guard button == PointerEvent.leftButton else {
            phase = .otherButton
            lastTap = nil
            return enter() + [event(.press, button, held: button)]
        }
        // On the desktop a mouse's drag scrolls no box
        if mouse {
            defer { phase = .drag }
            return enter() + [click()]
        }
        phase = .undecided
        // In a box the label is entered once the touch is known to be its own
        return inBox ? [] : enter()
    }

    /// It moves to `point`, `distance` points of the screen from where it came down. The point may be the last one, as a
    /// label its script moves by the drag stays under the finger
    public mutating func moved(to point: Point, distance: Double) -> [PointerEvent] {
        switch phase {
        case .undecided:
            let strayedBefore = strayed
            if distance > Self.slop { strayed = true }
            guard strayed, !inBox || (strayedBefore && distance > 2 * Self.slop) else { return [] }
            phase = .drag
            lastTap = nil
            let pressed = enter() + [event(.press, PointerEvent.leftButton, held: PointerEvent.leftButton)]
            last = point
            return pressed + [event(.move, held: PointerEvent.leftButton)]
        case .drag:
            if distance > Self.slop, !strayed {
                strayed = true
                lastTap = nil
            }
            last = point
            return [event(.move, held: down)]
        case .otherButton:
            last = point
            return [event(.move, held: down)]
        case .none, .longPress:
            return []
        }
    }

    /// Which of the mouse's buttons are held changed, some still being: Qt's values of those held
    public mutating func buttons(held now: Int) -> [PointerEvent] {
        guard mouse, phase == .drag || phase == .otherButton, now != 0, now != down else { return [] }
        lastTap = nil
        return Self.each(down ^ now).map { button in
            down ^= button
            return event(down & button != 0 ? .press : .release, button, held: down)
        }
    }

    // The buttons of a mask of them
    private static func each(_ mask: Int) -> [Int] {
        (0..<Int.bitWidth - 1).map { 1 << $0 }.filter { mask & $0 != 0 }
    }

    /// It has been held still for `longPress`
    public mutating func held() -> [PointerEvent] {
        guard awaitsLongPress else { return [] }
        phase = .longPress
        lastTap = nil
        return enter() + [event(.press, PointerEvent.rightButton, held: PointerEvent.rightButton)]
    }

    /// It lifts
    public mutating func up() -> [PointerEvent] {
        defer { phase = .none }
        guard phase == .undecided else { return released() }
        // A swipe too short for either the label or the box is no tap
        guard !strayed else {
            lastTap = nil
            return []
        }
        return enter() + [click(), event(.release, PointerEvent.leftButton)]
    }

    // The left button's press, a double click's soon after another's
    private mutating func click() -> PointerEvent {
        let second =
            lastTap.map {
                downAt - $0.time <= Self.doubleTap && abs(place.x - $0.place.x) <= Self.doubleTapReach
                    && abs(place.y - $0.place.y) <= Self.doubleTapReach
            } ?? false
        lastTap = second ? nil : (downAt, place)
        return event(second ? .doubleClick : .press, PointerEvent.leftButton, held: PointerEvent.leftButton)
    }

    /// It is taken away, by the scroll box or the system: a button that is down is let go
    public mutating func cancelled() -> [PointerEvent] {
        defer { phase = .none }
        lastTap = nil
        return released()
    }

    private mutating func released() -> [PointerEvent] {
        switch phase {
        case .drag, .otherButton:
            return Self.each(down).map { button in
                down ^= button
                return event(.release, button, held: down)
            }
        case .longPress: return [event(.release, PointerEvent.rightButton)]
        case .none, .undecided: return []
        }
    }

    private mutating func enter() -> [PointerEvent] {
        defer { enters = false }
        return enters ? [event(.enter)] : []
    }

    // A click's stays where it came down, as Android's; a drag's is where it has got to
    private func event(_ kind: PointerEvent.Kind, _ button: Int = 0, held: Int = 0) -> PointerEvent {
        PointerEvent(kind: kind, position: phase == .drag || phase == .otherButton ? last : start, button: button, buttons: held)
    }
}

/// Where a label placed on the screen takes touches, and which of its own pixels each is on
public struct LabelTouchArea: Sendable, Hashable {
    /// The least a clickable label's touches reach across and down, in points, as the HIG asks
    public static let least = 44.0

    /// From the top left of the label's visible part (`PlacedWindow.rect`): that part, grown about its middle to `least`
    /// for a clickable one, but not over another that takes touches: of rows of small labels, as a menu's, each keeps its
    /// own
    public let rect: LayoutRect
    private let placed: PlacedWindow

    /// How far two windows side by side may overlap, in points, as rounding leaves them
    private static let sliver = 1.5

    /// `others` are the visible parts of the windows beside it that take touches, placed in what the label is placed in.
    /// One it lies over, as its frame, leaves it its size. Nor do they reach out of `bounds`, what they are placed in.
    public init(_ placed: PlacedWindow, clickable: Bool, others: [LayoutRect] = [], bounds: LayoutRect? = nil) {
        self.placed = placed
        let own = placed.rect
        guard clickable, own.w < Self.least || own.h < Self.least else {
            rect = LayoutRect(0, 0, own.w, own.h)
            return
        }
        let w = max(own.w, Self.least)
        let h = max(own.h, Self.least)
        var left = own.x + (own.w - w) / 2
        var top = own.y + (own.h - h) / 2
        var right = left + w
        var bottom = top + h
        if let bounds {
            left = max(left, min(bounds.x, own.x))
            top = max(top, min(bounds.y, own.y))
            right = min(right, max(bounds.right, own.right))
            bottom = min(bottom, max(bounds.bottom, own.bottom))
        }
        for other in others where other.intersect(LayoutRect(left, top, right - left, bottom - top)) != nil {
            if other.bottom <= own.y + Self.sliver {
                top = max(top, min(other.bottom, own.y))
            } else if other.y >= own.bottom - Self.sliver {
                bottom = min(bottom, max(other.y, own.bottom))
            } else if other.right <= own.x + Self.sliver {
                left = max(left, min(other.right, own.x))
            } else if other.x >= own.right - Self.sliver {
                right = min(right, max(other.x, own.right))
            }
        }
        rect = LayoutRect(left - own.x, top - own.y, right - left, bottom - top)
    }

    /// Whether x and y points from the top left of the label's visible part are in it
    public func contains(_ x: Double, _ y: Double) -> Bool {
        x >= rect.x && x < rect.right && y >= rect.y && y < rect.bottom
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
