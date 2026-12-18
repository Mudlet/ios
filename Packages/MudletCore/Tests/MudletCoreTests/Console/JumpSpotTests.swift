import Testing
@testable import MudletCore

/// Where the jump to the newest line goes in the console, clear of the movement pad over the text wherever the player
/// put the pad
struct JumpSpotTests {
    private static let area = Size(width: 1_080, height: 1_600)
    private static let jump = Size(width: 400, height: 140)
    private static let m = 30

    private func spot(_ area: Size = area, ltr: Bool = true, clearOf: PxRect?) -> (x: Int, y: Int) {
        let r = JumpSpot.jumpSpot(area: area, jump: Self.jump, margin: Self.m, ltr: ltr, clearOf: clearOf)
        return (r.x, r.y)
    }

    private func pad(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double) -> PxRect {
        PxRect(left, top, right - left, bottom - top)
    }

    private func clear(_ spot: (x: Int, y: Int), _ pad: PxRect) -> Bool {
        Double(spot.x + Self.jump.width) <= pad.x || pad.right <= Double(spot.x) ||
            Double(spot.y + Self.jump.height) <= pad.y || pad.bottom <= Double(spot.y)
    }

    @Test func withNothingInItsWayItIsInTheBottomEndCorner() {
        let corner = (Self.area.width - Self.m - Self.jump.width, Self.area.height - Self.m - Self.jump.height)
        #expect(spot(clearOf: nil) == corner)
        // On the left in a language written from the right
        #expect(spot(ltr: false, clearOf: nil) == (Self.m, Self.area.height - Self.m - Self.jump.height))
        #expect(spot(clearOf: pad(0, 0, 300, 300)) == corner)
        #expect(JumpSpot.jumpSpot(area: Self.area, jump: Self.jump, margin: Self.m, ltr: true, clearOf: nil).size == Self.jump)
    }

    @Test func overThePadInTheBottomEndCornerItRisesAboveIt() {
        let p = pad(500, 1_200, 1_060, 1_580)
        let s = spot(clearOf: p)
        #expect(s == (Self.area.width - Self.m - Self.jump.width, 1_200 - Self.m - Self.jump.height))
        #expect(clear(s, p))
    }

    @Test func overAPadAcrossBothBottomCornersItGoesToTheBottomStartCornerIfThatIsClear_elseAboveIt() {
        // No room above a pad as tall as that: the other corner
        #expect(spot(clearOf: pad(560, 100, 1_060, 1_580)) == (Self.m, Self.area.height - Self.m - Self.jump.height))
        let across = pad(20, 900, 1_060, 1_580)
        let s = spot(clearOf: across)
        #expect(s == (Self.area.width - Self.m - Self.jump.width, 900 - Self.m - Self.jump.height))
        #expect(clear(s, across))
    }

    @Test func whereNoPlaceIsClearOfThePadItIsAsHighAsItGoesAboveIt() {
        // A console as short as a script's bars can make it, the pad nearly its height and across both bottom corners:
        // no place of the jump's size is clear of it, and the pad, drawn over the console, keeps its own taps
        let area = Size(width: 1_080, height: 520)
        #expect(spot(area, clearOf: pad(0, 40, 1_080, 510)) == (area.width - Self.m - Self.jump.width, 0))
    }
}
