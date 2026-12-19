import Testing

@testable import MudletCore

// A drag on the game title between games: the decisions in Android's GameSwipe, without its animations
@Suite struct GameSwipeTests {
    @Test func aDragFollowsTheFingerAsAShareOfTheWidth() {
        var swipe = GameSwipe()
        swipe.startDrag()
        swipe.drag(-0.25, canLeft: true, canRight: true)
        swipe.drag(-0.1, canLeft: true, canRight: true)
        #expect(abs(swipe.offset + 0.35) < 1e-9)
        swipe.drag(-2, canLeft: true, canRight: true)
        #expect(swipe.offset == -1, "never past the whole width")
    }

    @Test func towardASideWithNoGameItGivesOnlyALittle() {
        var swipe = GameSwipe()
        swipe.startDrag()
        swipe.drag(0.5, canLeft: true, canRight: false)
        #expect(swipe.offset > 0 && swipe.offset < GameSwipe.band)
        swipe.drag(100, canLeft: true, canRight: false)
        #expect(swipe.offset < GameSwipe.band, "the band's give is bounded")
        #expect(swipe.offset > 0.14)
    }

    @Test func aReleasePastTheCommitSwitchesAndShortOfItSpringsBack() {
        var swipe = GameSwipe()
        swipe.startDrag()
        swipe.drag(-0.39, canLeft: true, canRight: true)
        #expect(swipe.direction(fling: 0, canLeft: true, canRight: true) == 0)
        swipe.drag(-0.02, canLeft: true, canRight: true)
        #expect(swipe.direction(fling: 0, canLeft: true, canRight: true) == -1)
        swipe.drag(0.9, canLeft: true, canRight: true)
        #expect(swipe.direction(fling: 0, canLeft: true, canRight: true) == 1)
    }

    @Test func aFlingSwitchesHoweverShortOnlyTheWayTheGameWasDragged() {
        var swipe = GameSwipe()
        swipe.startDrag()
        swipe.drag(0.05, canLeft: true, canRight: true)
        #expect(swipe.direction(fling: 1, canLeft: true, canRight: true) == 1)
        #expect(
            swipe.direction(fling: -1, canLeft: true, canRight: true) == 0, "a fling back against the drag springs back"
        )
    }

    @Test func aDragTakesOverFromWhereASlideHadGot() {
        var swipe = GameSwipe()
        swipe.slid(to: 0.3)
        swipe.startDrag()
        swipe.drag(0.2, canLeft: true, canRight: true)
        #expect(abs(swipe.offset - 0.5) < 1e-9)
    }

    @Test func aDragDuringTheRubberBandsSpringBackTakesOverWithoutAJump() {
        func banded(_ dragged: Double) -> Double { dragged * GameSwipe.band / (GameSwipe.band + dragged) }
        var swipe = GameSwipe()
        swipe.startDrag()
        swipe.drag(0.3, canLeft: true, canRight: false)
        swipe.startDrag()
        swipe.drag(0.01, canLeft: true, canRight: false)
        #expect(abs(swipe.offset - banded(0.31)) < 1e-9, "on from where the finger had got")
        swipe.slid(to: banded(0.2))
        swipe.startDrag()
        swipe.drag(0, canLeft: true, canRight: false)
        #expect(abs(swipe.offset - banded(0.2)) < 1e-9, "from partway back")
        swipe.slid(to: 0.6)
        swipe.slid(to: 0.1)
        swipe.startDrag()
        swipe.drag(0.05, canLeft: true, canRight: true)
        #expect(abs(swipe.offset - 0.15) < 1e-9, "a game sliding in is where it is")
        swipe.startDrag()
        swipe.drag(-0.5, canLeft: false, canRight: true)
        swipe.startDrag()
        swipe.drag(-0.05, canLeft: false, canRight: true)
        #expect(abs(swipe.offset + banded(0.4)) < 1e-9, "the same to the left")
    }

    @Test func noFlingOrReleaseSwitchesTowardASideWithNoGame() {
        var swipe = GameSwipe()
        swipe.startDrag()
        swipe.drag(0.5, canLeft: true, canRight: false)
        #expect(swipe.direction(fling: 1, canLeft: true, canRight: false) == 0)
        swipe.slid(to: -0.5)
        #expect(swipe.direction(fling: 0, canLeft: false, canRight: true) == 0)
        #expect(swipe.direction(fling: 0, canLeft: true, canRight: true) == -1)
    }
}
