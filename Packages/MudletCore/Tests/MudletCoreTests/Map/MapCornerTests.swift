import Testing
@testable import MudletCore

/// A small mapper window grown in its corner with its panel beside it, and the app's map in the console's corner
struct MapCornerTests {
    // Rounding of a pixel
    let near = 0.01

    func expectRect(_ expected: PxRect, _ actual: PxRect?, sourceLocation: SourceLocation = #_sourceLocation) {
        let close = actual.map { a in
            [(expected.x, a.x), (expected.y, a.y), (expected.w, a.w), (expected.h, a.h)].allSatisfy { abs($0.0 - $0.1) < near }
        } ?? false
        #expect(close, "expected \(expected) but was \(String(describing: actual))", sourceLocation: sourceLocation)
    }

    func within(_ inner: PxRect, _ outer: PxRect) -> Bool {
        inner.x >= outer.x - near && inner.y >= outer.y - near && inner.right <= outer.right + near && inner.bottom <= outer.bottom + near
    }

    @Test func aSmallMapInTheTopRightGrowsToTwoFifthsOfTheAreaWithItsPanelUnderIt() throws {
        // A phone's game area 400 by 600 points at 2 pixels to the point, and a mapper 70 points square at its top right
        let area = PxRect(0, 0, 800, 1200)
        let corner = try #require(MapCorner.of(window: PxRect(640, 20, 140, 140), area: area, others: [], scale: 2))
        expectRect(PxRect(460, 20, 320, 320), corner.map)
        #expect(corner.below)
        #expect(corner.right)
        // As wide as the map, wider than three buttons, against its right edge, and as high as the map
        expectRect(PxRect(460, 340, 320, 320), corner.panel)
        expectRect(PxRect(460, 20, 320, 640), corner.bounds)
    }

    @Test func theMapKeepsItsShapeAndGrowsNoFurtherThanEitherSideAllows() throws {
        // Twice as wide as high: the width reaches two fifths first
        let corner = try #require(MapCorner.of(window: PxRect(300, 0, 100, 50), area: PxRect(0, 0, 400, 600), others: [], scale: 1))
        expectRect(PxRect(240, 0, 160, 80), corner.map)
        // Twice as high as wide, in a wide area: the height does
        let tall = try #require(MapCorner.of(window: PxRect(0, 0, 40, 80), area: PxRect(0, 0, 1000, 400), others: [], scale: 1))
        expectRect(PxRect(0, 0, 80, 160), tall.map)
        #expect(!tall.right)
    }

    @Test func aNarrowAreaGrowsTheMapToTheLeastAndAWideOneNoFurtherThanTheMost() {
        // Two fifths of 250 points is less than 120
        expectRect(PxRect(130, 0, 120, 120), MapCorner.of(window: PxRect(200, 0, 50, 50), area: PxRect(0, 0, 250, 600), others: [], scale: 1)?.map)
        // The panel is never wider than the area
        expectRect(PxRect(0, 120, 150, 120), MapCorner.of(window: PxRect(100, 0, 50, 50), area: PxRect(0, 0, 150, 600), others: [], scale: 1)?.panel)
        // And of 1200 points more than 320
        expectRect(PxRect(880, 0, 320, 320), MapCorner.of(window: PxRect(1100, 0, 100, 100), area: PxRect(0, 0, 1200, 900), others: [], scale: 1)?.map)
    }

    @Test func aMapInTheBottomLeftGrowsUpAndRightWithItsPanelOverIt() throws {
        let corner = try #require(MapCorner.of(window: PxRect(10, 500, 50, 50), area: PxRect(0, 0, 400, 600), others: [], scale: 1))
        expectRect(PxRect(10, 390, 160, 160), corner.map)
        #expect(!corner.below)
        #expect(!corner.right)
        expectRect(PxRect(10, 230, 160, 160), corner.panel)
        expectRect(PxRect(10, 230, 160, 320), corner.bounds)
        // Near the top, the panel is as high as the room over the map
        let high = try #require(MapCorner.of(window: PxRect(10, 100, 50, 50), area: PxRect(0, 0, 400, 200), others: [], scale: 1))
        expectRect(PxRect(10, 56, 94, 94), high.map)
        expectRect(PxRect(10, 0, 152, 56), high.panel)
    }

    @Test func aMapAsLargeAsItWouldGrowKeepsItsSizeAndOneWithNoRoomForThePanelIsDrawnWhereItIs() throws {
        let phone = PxRect(0, 0, 400, 600)
        let large = try #require(MapCorner.of(window: PxRect(200, 0, 200, 300), area: phone, others: [], scale: 1))
        expectRect(PxRect(200, 0, 200, 300), large.map)
        expectRect(PxRect(200, 300, 200, 300), large.panel)
        // Nor over another window, but over the background they are both on
        let chat = PxRect(200, 300, 200, 100)
        #expect(MapCorner.of(window: PxRect(200, 0, 200, 300), area: phone, others: [chat], scale: 1) == nil)
        let background = PxRect(200, 0, 200, 600)
        expectRect(PxRect(200, 300, 200, 300), MapCorner.of(window: PxRect(200, 0, 200, 300), area: phone, others: [background], scale: 1)?.panel)
        // A row of buttons more fits under it, and no less
        expectRect(PxRect(200, 0, 200, 544), MapCorner.of(window: PxRect(200, 0, 200, 544), area: phone, others: [], scale: 1)?.map)
        #expect(MapCorner.of(window: PxRect(200, 0, 200, 545), area: phone, others: [], scale: 1) == nil)
        // A short area, a keyboard's height under it: the map grows only as far as leaves a row of buttons under it
        let short = PxRect(0, 0, 800, 100)
        expectRect(PxRect(756, 0, 44, 44), MapCorner.of(window: PxRect(760, 0, 40, 40), area: short, others: [], scale: 1)?.map)
        #expect(MapCorner.of(window: PxRect(750, 0, 50, 50), area: short, others: [], scale: 1) == nil)
        // Nor one with no size
        #expect(MapCorner.of(window: PxRect(0, 0, 0, 50), area: phone, others: [], scale: 1) == nil)
    }

    @Test func theMapStopsShortOfAnotherWindowButNotOfOneItWasAlreadyOver() throws {
        let area = PxRect(0, 0, 400, 600)
        let window = PxRect(320, 0, 80, 80)
        // A gauge to its left, up to 280 across: it grows to 120 wide, its right edge kept
        let gauge = PxRect(260, 0, 20, 20)
        let stopped = try #require(MapCorner.of(window: window, area: area, others: [gauge], scale: 1))
        #expect(abs(stopped.map.right - 400) < near)
        #expect(abs(stopped.map.w - 120) < near)
        #expect(stopped.map.intersect(gauge) == nil)
        // The background the map is on, and a gauge already over it, stop nothing
        let background = PxRect(0, 0, 400, 100)
        let over = PxRect(330, 10, 20, 20)
        expectRect(PxRect(240, 0, 160, 160), MapCorner.of(window: window, area: area, others: [background, over], scale: 1)?.map)
        // Nor does one touching it
        let touching = try #require(MapCorner.of(window: window, area: area, others: [PxRect(300, 0, 20, 20)], scale: 1))
        expectRect(PxRect(320, 0, 80, 80), touching.map)
        expectRect(PxRect(248, 80, 152, 80), touching.panel)
        // A small one stops short of a window under it, and its panel goes over that
        let under = try #require(MapCorner.of(window: window, area: area, others: [PxRect(200, 100, 200, 20)], scale: 1))
        expectRect(PxRect(300, 0, 100, 100), under.map)
        expectRect(PxRect(248, 100, 152, 100), under.panel)
    }

    @Test func theMapAndItsPanelAreInsideTheAreaAndNeverOverlap() {
        var grown = 0
        for (aw, ah) in [(320.0, 430.0), (320, 200), (640, 250), (411, 605), (800, 136), (1200, 800)] {
            let area = PxRect(0, 0, aw, ah)
            for x in 0...9 {
                for y in 0...9 {
                    for size in [20.0, 50, 90, 140, 300] {
                        let window = PxRect((aw - size) * Double(x) / 9, (ah - size) * Double(y) / 9, size, size * 0.75)
                        guard within(window, area), let corner = MapCorner.of(window: window, area: area, others: [], scale: 1) else { continue }
                        grown += 1
                        let what = "\(window) in \(area): \(corner)"
                        #expect(corner.map.intersect(corner.panel) == nil, "\(what)")
                        #expect(within(corner.map, area) && within(corner.panel, area), "\(what)")
                        #expect(corner.map.w >= window.w && corner.map.h >= window.h - near, "\(what)")
                        #expect(corner.panel.h >= MapCorner.row - near && corner.panel.h <= max(corner.map.h, MapCorner.row) + near, "\(what)")
                        #expect(corner.map.w <= max(aw * MapCorner.fraction, MapCorner.minSide, window.w) + near, "\(what)")
                    }
                }
            }
        }
        #expect(grown > 500, "\(grown) grew")
    }

    @Test func theAppsMapGrowsFromASquareAtTheConsolesTopRightAsASmallMapperDoes() throws {
        // A phone's console, 360 by 500 points: 0.4 of its width across and down, its panel under it, three buttons
        // wide, little wider than the map
        let phone = try #require(MapCorner.ofAppMap(area: PxRect(0, 0, 360, 500), others: [], scale: 1))
        expectRect(PxRect(216, 0, 144, 144), phone.map)
        expectRect(PxRect(208, 144, 152, 144), phone.panel)
        #expect(phone.right && phone.below)
        // A tablet's, at 2 pixels to the point, below the title bar: 0.4 of its height, the shorter way
        let tablet = try #require(MapCorner.ofAppMap(area: PxRect(0, 100, 1600, 1000), others: [], scale: 2))
        expectRect(PxRect(1200, 100, 400, 400), tablet.map)
        expectRect(PxRect(1200, 500, 400, 400), tablet.panel)
        // A large one's is no larger than 320 points
        expectRect(PxRect(1680, 0, 320, 320), MapCorner.ofAppMap(area: PxRect(0, 0, 2000, 2000), others: [], scale: 1)?.map)

        // Too short for the least of it and a row of buttons, as a landscape phone's console above the keyboard, or too
        // narrow for the least of it: none
        #expect(MapCorner.ofAppMap(area: PxRect(0, 0, 640, 150), others: [], scale: 1) == nil)
        #expect(MapCorner.ofAppMap(area: PxRect(0, 0, 100, 500), others: [], scale: 1) == nil)

        // A label over the console that the least of it is clear of stops it short; with one where the least of it
        // would be, none, as it would hide the label
        let stopped = try #require(MapCorner.ofAppMap(area: PxRect(0, 0, 360, 500), others: [PxRect(220, 130, 10, 10)], scale: 1))
        #expect(abs(stopped.map.w - 130) < near)
        #expect(abs(stopped.map.right - 360) < near)
        #expect(MapCorner.ofAppMap(area: PxRect(0, 0, 360, 500), others: [PxRect(300, 50, 20, 20)], scale: 1) == nil)
    }
}
