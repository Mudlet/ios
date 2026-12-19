@testable import MudletCore
import Testing

// Where the pad over the text is, in the bottom corner of its side until moved, a drag as a share of the room the area
// leaves it, and inside the area whatever size it becomes after: Android's PadPlaceTest
@Suite struct PadPlaceTests {
    // A phone's text area upright, and the Classic pad's size in it
    private static let area = Size(width: 1_080, height: 1_600)
    private static let pad = Size(width: 700, height: 450)

    private func offset(_ place: PadPlace, area: Size = area, pad: Size = pad) -> Point { place.offset(area: area, pad: pad) }

    private func dragged(_ place: PadPlace, _ dx: Double, _ dy: Double) -> PadPlace {
        place.dragged(dx: dx, dy: dy, area: Self.area, pad: Self.pad)
    }

    private static let roomX = Double(area.width - pad.width)
    private static let roomY = Double(area.height - pad.height)

    @Test func untilMovedItIsInTheBottomCornerOfItsSide() {
        #expect(offset(.corner(.left)) == Point(x: 0, y: Self.roomY))
        #expect(offset(.corner(.right)) == Point(x: Self.roomX, y: Self.roomY))
    }

    @Test func aDragMovesItByTheDragsDistanceAndNoFurtherThanTheAreasEdges() {
        let place = dragged(.corner(.right), -200, -500)
        #expect(offset(place) == Point(x: Self.roomX - 200, y: Self.roomY - 500))

        let past = dragged(place, -5_000, -5_000)
        #expect(offset(past) == Point(x: 0, y: 0), "a drag past the top left corner stops there")
        #expect(past == PadPlace(0, 0))
        #expect(dragged(past, 9_000, 9_000) == PadPlace(1, 1), "and past the bottom right")
    }

    @Test func afterAResizeItStaysInsideTheAreaAtTheSameShareOfTheRoom() {
        let place = dragged(.corner(.right), -400, -1_000)
        let before = offset(place)
        // Turned on its side, then the keyboard up, then a larger pad (a larger font), then a window smaller than the pad
        let sizes = [
            (Size(width: 2_000, height: 900), Self.pad), (Size(width: 1_080, height: 700), Self.pad),
            (Self.area, Size(width: 900, height: 600)), (Size(width: 500, height: 300), Self.pad),
        ]
        for (area, pad) in sizes {
            let at = offset(place, area: area, pad: pad)
            let inside = at.x >= 0 && at.y >= 0
                && (at.x + Double(pad.width) <= Double(area.width) || at.x == 0)
                && (at.y + Double(pad.height) <= Double(area.height) || at.y == 0)
            #expect(inside, "in \(area) the pad \(pad) at \(at) is inside it")
            if area.width > pad.width {
                #expect(abs(before.x / Self.roomX - at.x / Double(area.width - pad.width)) <= 0.01, "across \(area)")
            }
            if area.height > pad.height {
                #expect(abs(before.y / Self.roomY - at.y / Double(area.height - pad.height)) <= 0.01, "down \(area)")
            }
        }
        #expect(offset(place) == before, "back as it was, back where it was")
    }

    @Test func theMovesStepAQuarterOfTheRoomAndTheCornersAreTheCorners() {
        let corner = PadPlace.corner(.right)
        #expect(corner.moved(.left) == PadPlace(0.75, 1))
        #expect(corner.moved(.up) == PadPlace(1, 0.75))
        #expect(corner.moved(.right) == corner, "no further than the edge")
        #expect(corner.moved(.down) == corner, "no further than the edge")
        #expect(corner.moved(.left).moved(.left) == PadPlace(0.5, 1))
        #expect(offset(corner.moved(.topLeft)) == Point(x: 0, y: 0))
        #expect(offset(corner.moved(.topRight)) == Point(x: Self.roomX, y: 0))
        #expect(offset(corner.moved(.bottomLeft)) == Point(x: 0, y: Self.roomY))
        #expect(offset(PadPlace(0.3, 0.2).moved(.bottomRight)) == Point(x: Self.roomX, y: Self.roomY))
    }

    @Test func itsSideIsTheHalfItIsInAndAnotherSideMirrorsIt() {
        #expect(PadPlace(0.2, 0.4).side == .left)
        #expect(PadPlace(0.8, 0.4).side == .right)
        #expect(PadPlace(0.5, 0.4).side == nil, "the very middle is neither")
        #expect(PadPlace(0.2, 0.4).on(.left) == PadPlace(0.2, 0.4))
        #expect(abs(PadPlace(0.2, 0.4).on(.right).x - 0.8) <= 1e-6)
        #expect(PadPlace(0.5, 0.4).on(.right) == PadPlace(0.5, 0.4))
    }

    @Test func aDropAcrossTheMiddleSetsTheOtherSideWhichLeavesItWhereItWasDropped() {
        let dropped = dragged(.corner(.right), -900, 0)
        #expect(dropped.side(or: .right) == .left)
        #expect(dropped.on(dropped.side(or: .right)) == dropped, "read back through that side, it stays")
        #expect(PadPlace(0.5, 1).side(or: .right) == .right, "in the very middle the side stays as it was")
        #expect(PadPlace(0.5, 1).side(or: .left) == .left)
    }

    @Test func itFitsOverTheTextOnlyWhereTheAreaHoldsItWhole() {
        #expect(PadPlace.fits(area: Self.area, pad: Self.pad))
        #expect(PadPlace.fits(area: Self.pad, pad: Self.pad), "just as large")
        #expect(!PadPlace.fits(area: Size(width: 1_080, height: 400), pad: Self.pad), "a console lower than the pad")
        #expect(!PadPlace.fits(area: Size(width: 600, height: 1_600), pad: Self.pad), "narrower than the pad")
        #expect(PadPlace.fits(area: Self.area, pad: .zero), "not measured yet")
    }
}
