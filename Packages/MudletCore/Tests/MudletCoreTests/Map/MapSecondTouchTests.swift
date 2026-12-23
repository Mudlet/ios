import Foundation
import Testing

@testable import MudletCore

@Suite struct MapSecondTouchTests {
    private let room = Point(x: 100, y: 200)

    /// A tap at `at`, lifted at `time`
    private func tapped(_ at: Point, time: Double) -> MapSecondTouch {
        var touch = MapSecondTouch()
        touch.down(at, time: time - 0.05)
        touch.up(at, time: time)
        return touch
    }

    @Test func aTouchSoonAfterATapAndNearItIsItsSecond() {
        var touch = tapped(room, time: 10)
        #expect(!touch.isSecond)
        touch.down(Point(x: 110, y: 190), time: 10.3)
        #expect(touch.isSecond)
    }

    @Test func aTouchLaterOrFurtherIsOneOfItsOwn() {
        var late = tapped(room, time: 10)
        late.down(room, time: 10.4)
        #expect(!late.isSecond)
        var far = tapped(room, time: 10)
        far.down(Point(x: 100, y: 301), time: 10.1)
        #expect(!far.isSecond)
    }

    @Test func aTouchAfterADragOrAPinchIsNotItsSecondWhereverThatLifted() {
        var touch = MapSecondTouch()
        touch.down(room, time: 10)
        touch.moves()
        touch.up(room, time: 10.1)
        touch.down(room, time: 10.2)
        #expect(!touch.isSecond)
    }

    @Test func aFlickToldOfFirstAsItLiftsIsNoTap() {
        var touch = MapSecondTouch()
        touch.down(room, time: 10)
        touch.up(Point(x: 100, y: 230), time: 10.05)
        touch.down(room, time: 10.05)
        #expect(!touch.isSecond, "the same finger's first move, told of after its lift")
    }

    @Test func aSecondTouchsFlickToldOfAfterItsLiftStillZooms() {
        var touch = tapped(room, time: 10)
        touch.down(room, time: 10.1)
        touch.up(Point(x: 100, y: 260), time: 10.15)
        touch.down(room, time: 10.15)
        touch.moves()
        #expect(touch.isSecond && touch.zoomed)
        touch.down(room, time: 10.3)
        #expect(!touch.isSecond && !touch.zoomed, "another finger there, later")
    }

    @Test func aFingerThatRestedOnTheMapHasNotTappedIt() {
        var touch = MapSecondTouch()
        touch.down(room, time: 10)
        touch.up(room, time: 12)
        touch.down(room, time: 12.1)
        #expect(!touch.isSecond)
    }

    @Test func aTouchTheSystemTookIsForgotten() {
        var touch = tapped(room, time: 10)
        touch.down(room, time: 10.1)
        touch.moves()
        touch.over()
        #expect(touch.isNew(room))
        touch.down(room, time: 11)
        #expect(!touch.isSecond && !touch.zoomed)
    }

    @Test func aThirdTapStartsAfresh() {
        var touch = tapped(room, time: 10)
        touch.down(room, time: 10.1)
        touch.up(room, time: 10.2)
        touch.down(room, time: 10.3)
        #expect(!touch.isSecond, "a double tap's second tap starts no other")
    }

    @Test func aTouchToldOfAgainAsItMovesStaysWhatItWas() {
        var touch = tapped(room, time: 10)
        touch.down(room, time: 10.1)
        touch.moves()
        #expect(!touch.isNew(room))
        touch.down(room, time: 11)
        #expect(touch.isSecond && touch.zoomed)
    }

    @Test func aTouchThatZoomedIsKnownUntilTheNextGoesDown() {
        var touch = tapped(room, time: 10)
        touch.down(room, time: 10.1)
        touch.moves()
        touch.up(room, time: 10.5)
        #expect(touch.isSecond && touch.zoomed, "for the gestures that end after it")
        touch.down(room, time: 10.6)
        #expect(!touch.isSecond && !touch.zoomed)
    }

    @Test func aDragDownZoomsInAsFarAsTheSameUpZoomsOut() {
        #expect(abs(MapSecondTouch.zoom(draggedDown: 100) - M_E) < 1e-9)
        #expect(abs(MapSecondTouch.zoom(draggedDown: 40) * MapSecondTouch.zoom(draggedDown: -40) - 1) < 1e-9)
        // Step by step as at once
        #expect(abs(MapSecondTouch.zoom(draggedDown: 30) * MapSecondTouch.zoom(draggedDown: 70) - M_E) < 1e-9)
    }
}
