import Testing

@testable import MudletCore

// A touch on a label as Mudlet's pointer events: Android's labelGestures (ScriptLabel.kt)
@Suite struct LabelTouchTests {
    private let at = Point(x: 5, y: 7)
    private static let left = PointerEvent.leftButton
    private static let right = PointerEvent.rightButton

    private func event(_ kind: PointerEvent.Kind, _ button: Int = 0, held: Int = 0, at point: Point? = nil) -> PointerEvent {
        PointerEvent(kind: kind, position: point ?? at, button: button, buttons: held)
    }

    @Test func aTapIsTheLeftButtonsClick() {
        var touch = LabelTouch()
        #expect(touch.down(at: at, time: .zero) == [event(.enter)])
        #expect(touch.awaitsLongPress && !touch.isTheLabels)
        #expect(touch.moved(to: Point(x: 6, y: 7), distance: 4) == [], "a finger is never quite still")
        #expect(touch.up() == [event(.press, Self.left, held: Self.left), event(.release, Self.left)])
        #expect(!touch.awaitsLongPress)
    }

    @Test func aSecondTapSoonAfterIsADoubleClick_andAThirdIsNot() {
        var touch = LabelTouch()
        func tap(_ milliseconds: Int) -> PointerEvent.Kind? {
            _ = touch.down(at: at, time: .milliseconds(milliseconds))
            return touch.up().first?.kind
        }
        #expect(tap(1000) == .press)
        #expect(tap(1250) == .doubleClick)
        #expect(tap(1500) == .press)
        #expect(tap(1900) == .press, "too late")

        // Nor one elsewhere on the label, as on a compass
        _ = touch.down(at: at, place: Point(x: 10, y: 10), time: .seconds(5))
        _ = touch.up()
        _ = touch.down(at: Point(x: 80, y: 7), place: Point(x: 90, y: 10), time: .milliseconds(5200))
        #expect(touch.up().first?.kind == .press)
    }

    @Test func aFingerHeldStillIsTheRightButton_untilItLifts() {
        var touch = LabelTouch()
        _ = touch.down(at: at, time: .zero)
        #expect(touch.held() == [event(.press, Self.right, held: Self.right)])
        #expect(touch.isTheLabels)
        #expect(touch.moved(to: Point(x: 50, y: 50), distance: 60) == [])
        #expect(touch.up() == [event(.release, Self.right)])
    }

    @Test func aDragIsTheLeftButtonHeldAsItMoves() {
        var touch = LabelTouch()
        _ = touch.down(at: at, time: .zero)
        let near = Point(x: 20, y: 7)
        let far = Point(x: 40, y: 9)
        #expect(
            touch.moved(to: near, distance: 15)
                == [event(.press, Self.left, held: Self.left), event(.move, held: Self.left, at: near)])
        #expect(touch.isTheLabels && !touch.awaitsLongPress)
        #expect(touch.held() == [])
        #expect(
            touch.moved(to: near, distance: 25) == [event(.move, held: Self.left, at: near)],
            "a label its script moves stays under the finger")
        #expect(touch.moved(to: far, distance: 35) == [event(.move, held: Self.left, at: far)])
        #expect(touch.up() == [event(.release, Self.left, at: far)])
        // No double click with the tap after it
        _ = touch.down(at: at, time: .milliseconds(100))
        #expect(touch.up().first?.kind == .press)
    }

    @Test func aMousesRightButtonIsItsOwn_andItsLeftHeldStillIsNoLongPress() {
        var touch = LabelTouch()
        #expect(
            touch.down(at: at, time: .zero, mouse: true, button: Self.right)
                == [event(.enter), event(.press, Self.right, held: Self.right)])
        #expect(touch.up() == [event(.release, Self.right)])
        // Down as it goes down, for a script that acts till it is let go
        #expect(touch.down(at: at, time: .seconds(1), mouse: true).map(\.kind) == [.enter, .press])
        #expect(!touch.awaitsLongPress && !touch.isTheLabels, "a link's click is still the link's")
        #expect(touch.held() == [])
        #expect(touch.up() == [event(.release, Self.left)])
        #expect(touch.down(at: at, time: .milliseconds(1200), mouse: true).last?.kind == .doubleClick)
        let far = Point(x: 40, y: 7)
        #expect(touch.moved(to: far, distance: 35) == [event(.move, held: Self.left, at: far)])
        #expect(touch.isTheLabels)
        #expect(touch.up() == [event(.release, Self.left, at: far)])
        // The middle one is no left click
        #expect(touch.down(at: at, time: .seconds(2), mouse: true, button: 4).last == event(.press, 4, held: 4))
        #expect(touch.moved(to: far, distance: 35) == [event(.move, held: 4, at: far)])
        #expect(touch.up() == [event(.release, 4, at: far)])
    }

    @Test func aMouseTheLabelKnowsIsOverItEntersItNoSecondTime() {
        var touch = LabelTouch()
        #expect(touch.down(at: at, time: .zero, mouse: true, entered: true).map(\.kind) == [.press])
        #expect(touch.up().map(\.kind) == [.release])
        #expect(
            touch.down(at: at, time: .seconds(1), mouse: true, inBox: true, entered: true).map(\.kind) == [.press],
            "nor does it wait to be told from a scroll")
        _ = touch.up()
        #expect(touch.down(at: at, time: .seconds(2), mouse: true, button: Self.right, entered: true).map(\.kind) == [.press])
    }

    @Test func aDragAScrollBoxTakesIsNotTheLabels() {
        var touch = LabelTouch()
        #expect(touch.down(at: at, time: .zero, inBox: true) == [])
        #expect(touch.moved(to: Point(x: 5, y: 20), distance: 13) == [], "the box's till twice the slop")
        #expect(touch.held() == [], "it is not held still")
        #expect(touch.up() == [], "nor a tap, for one too short for the box")
        _ = touch.down(at: at, time: .zero, inBox: true)
        #expect(touch.cancelled() == [])
        // One the box leaves is the label's, which is entered first; so is a tap, and a finger held still
        _ = touch.down(at: at, time: .seconds(1), inBox: true)
        #expect(touch.moved(to: Point(x: 30, y: 7), distance: 25) == [], "a flick this far at once may be the box's")
        #expect(touch.moved(to: Point(x: 32, y: 7), distance: 27).map(\.kind) == [.enter, .press, .move])
        _ = touch.up()
        _ = touch.down(at: at, time: .seconds(2), inBox: true)
        #expect(touch.up().map(\.kind) == [.enter, .press, .release])
        _ = touch.down(at: at, time: .seconds(3), inBox: true)
        #expect(touch.held().map(\.kind) == [.enter, .press])
    }

    @Test func aTouchTakenAwayLetsItsButtonGo() {
        var touch = LabelTouch()
        _ = touch.down(at: at, time: .zero)
        #expect(touch.cancelled() == [])
        _ = touch.down(at: at, time: .zero)
        _ = touch.held()
        #expect(touch.cancelled() == [event(.release, Self.right)])
        _ = touch.down(at: at, time: .zero)
        _ = touch.moved(to: Point(x: 30, y: 7), distance: 25)
        #expect(touch.cancelled() == [event(.release, Self.left, at: Point(x: 30, y: 7))])
        #expect(touch.up() == [])
    }

    // A label of 100 by 20 pixels at half its size, its left 10 points cut by its parent
    private func placed(_ rect: LayoutRect, full: LayoutRect) -> PlacedWindow {
        let window = ScriptWindowInfo(
            name: "hp", kind: WindowKind.label, geometry: Rect(x: 0, y: 0, width: 100, height: 20), visible: true,
            shown: true)
        return PlacedWindow(window, rect: rect, full: full)
    }

    @Test func aTouchIsOnTheLabelsOwnPixels() {
        let area = LabelTouchArea(
            placed(LayoutRect(10, 0, 40, 10), full: LayoutRect(0, 0, 50, 10)), clickable: false)
        #expect(area.rect == LayoutRect(0, 0, 40, 10))
        #expect(area.point(0, 0) == Point(x: 20, y: 0))
        #expect(area.point(15, 5) == Point(x: 50, y: 10))
        #expect(area.point(400, -9) == Point(x: 99, y: 0), "kept inside, as the engine requires")
    }

    @Test func aClickableLabelIsTouchedWithinAFingersSize() {
        let area = LabelTouchArea(
            placed(LayoutRect(10, 0, 40, 10), full: LayoutRect(0, 0, 50, 10)), clickable: true)
        #expect(area.rect == LayoutRect(-2, -17, 44, 44))
        #expect(area.point(-2, -17) == Point(x: 16, y: 0))
        #expect(area.point(0, 26) == Point(x: 20, y: 19))
    }

    // Rows of 20 points, as a Geyser menu's, over their frame, with a text box right of them
    @Test func aSmallLabelsTouchesDoNotReachOverAnother() {
        let frame = LayoutRect(0, 0, 200, 200)
        let rows = (0..<3).map { LayoutRect(10, 50 + Double($0) * 20, 30, 20) }
        let field = LayoutRect(42, 50, 100, 60)
        func area(_ row: Int) -> LayoutRect {
            LabelTouchArea(
                placed(rows[row], full: rows[row]), clickable: true, others: [frame, field] + rows
            ).rect
        }
        #expect(area(0) == LayoutRect(-7, -12, 39, 32), "up to the field, and to the row under it")
        #expect(area(1) == LayoutRect(-7, 0, 39, 20))
        #expect(area(2) == LayoutRect(-7, 0, 39, 32))
        // At 0.7 points to a pixel, a row's foot is a sliver under the next one's top
        // Nor out of what holds them
        #expect(
            LabelTouchArea(
                placed(rows[0], full: rows[0]), clickable: true, bounds: LayoutRect(10, 45, 100, 100)
            ).rect == LayoutRect(0, -5, 37, 37))
        let upper = LayoutRect(0, 160 * 0.7, 50, 20 * 0.7)
        let lower = LayoutRect(0, 180 * 0.7, 50, 20 * 0.7)
        #expect(upper.intersect(lower) != nil)
        #expect(LabelTouchArea(placed(lower, full: lower), clickable: true, others: [upper]).rect.y == 0)
    }

    @Test func aLargeLabelTakesTouchesWhereItIs() {
        let large = LabelTouchArea(
            placed(LayoutRect(0, 0, 100, 60), full: LayoutRect(0, 0, 100, 60)), clickable: true)
        #expect(large.rect == LayoutRect(0, 0, 100, 60))
    }

    @Test func aSecondMouseButtonIsPressedAndLetGoAsTheFirstIsHeld() {
        var touch = LabelTouch()
        _ = touch.down(at: at, time: .zero, mouse: true)
        #expect(touch.buttons(held: 1) == [])
        #expect(touch.buttons(held: 3) == [event(.press, Self.right, held: 3)])
        #expect(touch.moved(to: at, distance: 1) == [event(.move, held: 3)])
        #expect(touch.buttons(held: 2) == [event(.release, 1, held: 2)])
        #expect(touch.up() == [event(.release, Self.right)])
        // Both lifted at once
        _ = touch.down(at: at, time: .seconds(1), mouse: true)
        _ = touch.buttons(held: 3)
        #expect(touch.up() == [event(.release, 1, held: 2), event(.release, Self.right)])
        // A finger has none
        _ = touch.down(at: at, time: .seconds(2))
        #expect(touch.buttons(held: 3) == [])
    }
}
