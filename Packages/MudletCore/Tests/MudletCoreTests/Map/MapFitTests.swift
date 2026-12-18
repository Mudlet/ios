import Testing
@testable import MudletCore

/// Where a map frame is drawn in its box, where a touch on it lands, and a pinch as wheel notches
struct MapFitTests {
    @Test func aFrameIsScaledAlikeBothWaysAndCentredInItsBox() {
        // 200 by 100 in a box 600 by 400 at (50, 20): scaled 3 times, 50 above and below
        let fit = MapFit(frameW: 200, frameH: 100, box: PxRect(50, 20, 600, 400))
        #expect(fit.scale == 3)
        #expect(fit.drawn == PxRect(50, 70, 600, 300))
        #expect(fit.centre == MapPoint(100, 50))
    }

    @Test func aFrameShownInTheCornerIsAsLargeAsWhereItWasDrawnForWithItsMiddleInTheCorners() {
        // The frame behind the text, 360 by 580, drawn for a console of 1080 by 1740 pixels: 3 to each of its pixels, as
        // the map in front shows it, its middle, where the player is, in the corner's middle
        let corner = PxRect(700, 0, 380, 380)
        let fit = MapFit.centred(frameW: 360, frameH: 580, whole: PxRect(0, 0, 1080, 1740), box: corner)
        #expect(fit.scale == 3)
        #expect(fit.drawn == PxRect(350, -680, 1080, 1740))
        #expect(fit.toFrame(890, 190) == MapPoint(180, 290))
        // Above a keyboard the console is wider than tall: Mudlet sizes the rooms by its height then
        let wide = MapFit.centred(frameW: 360, frameH: 580, whole: PxRect(0, 0, 1080, 540), box: corner)
        #expect(wide.scale == 1.5)
        #expect(wide.drawn == PxRect(620, -245, 540, 870))
        // Nor is a frame for a console with no size drawn
        #expect(MapFit.centred(frameW: 360, frameH: 580, whole: PxRect(0, 0, 0, 0), box: corner).scale == 0)
    }

    @Test func aFrameDrawnForAnotherSizeIsShownAsTheEngineWillDrawTheMapAtThisOne() {
        // The frame behind the text, 360 by 580, under the map in front's search, 1080 by 1500 pixels: the shorter side of
        // both is across, so the rooms stay 3 pixels to each of theirs, about the same middle, 120 cut off above and below
        let taller = MapFit(frameW: 360, frameH: 580, box: PxRect(0, 100, 1080, 1500), asRedrawn: true)
        #expect(taller.scale == 3)
        #expect(taller.drawn == PxRect(0, -20, 1080, 1740))
        #expect(taller.toFrame(540, 850) == MapPoint(180, 290))
        // Fitted whole it would be smaller, and jump as the next frame comes
        #expect(MapFit(frameW: 360, frameH: 580, box: PxRect(0, 100, 1080, 1500)).scale == 1500.0 / 580)

        // And back behind the text, the frame of the map in front is short of the console's top and bottom
        let shorter = MapFit(frameW: 360, frameH: 500, box: PxRect(0, 0, 1080, 1740), asRedrawn: true)
        #expect(shorter.scale == 3)
        #expect(shorter.drawn == PxRect(0, 120, 1080, 1500))
        #expect(shorter.toFrame(540, 60) == nil)

        // Above a keyboard the box is wider than tall: Mudlet sizes the rooms by its height then
        let wide = MapFit(frameW: 360, frameH: 580, box: PxRect(0, 0, 1080, 540), asRedrawn: true)
        #expect(wide.scale == 1.5)
        #expect(wide.drawn == PxRect(270, -165, 540, 870))

        // A frame drawn for this box is where fitting it whole has it
        let same = MapFit(frameW: 360, frameH: 580, box: PxRect(0, 0, 1080, 1740), asRedrawn: true)
        #expect(MapFit(frameW: 360, frameH: 580, box: PxRect(0, 0, 1080, 1740)).drawn == same.drawn)
        #expect(MapFit(frameW: 0, frameH: 580, box: PxRect(0, 0, 1080, 1740), asRedrawn: true).scale == 0)
        #expect(MapFit(frameW: 360, frameH: 580, box: PxRect(0, 0, 1080, 0), asRedrawn: true).scale == 0)
    }

    @Test func theMapIsAskedForAtTheScaleItIsDrawnAtWithinWhatTheEngineTakes() {
        #expect(MapFit(frameW: 200, frameH: 100, box: PxRect(50, 20, 600, 400)).renderScale == 3)
        // A small mapper filling a phone's pane: drawn 6.17 times larger
        #expect(abs(MapFit(frameW: 175, frameH: 150, box: PxRect(0, 0, 1080, 2000)).renderScale - 6.17) <= 1e-9)
        // Within the engine's 1 to 8, and 1 for no size
        #expect(MapFit(frameW: 400, frameH: 300, box: PxRect(0, 0, 200, 150)).renderScale == 1)
        #expect(MapFit(frameW: 20, frameH: 20, box: PxRect(0, 0, 1000, 1000)).renderScale == MapFit.maxRenderScale)
        #expect(MapFit(frameW: 0, frameH: 100, box: PxRect(0, 0, 100, 100)).renderScale == 1)
    }

    @Test func aTouchGoesBackToThePointOfTheFrameUnderIt() {
        let fit = MapFit(frameW: 200, frameH: 100, box: PxRect(50, 20, 600, 400))
        #expect(fit.toFrame(50, 70) == MapPoint(0, 0))
        #expect(fit.toFrame(350, 220) == MapPoint(100, 50))
        #expect(fit.toFrame(81.5, 130) == MapPoint(10.5, 20))
        // Its last pixel is still inside the frame
        #expect(fit.toFrame(649.9, 369.9) == MapPoint(199, 99))
        // Above the drawing, in the box's band, and right of the box: nothing
        #expect(fit.toFrame(350, 60) == nil)
        #expect(fit.toFrame(650, 200) == nil)
    }

    @Test func aPointOffTheFrameStillHasItsPlaceOnTheMap() throws {
        let fit = MapFit(frameW: 200, frameH: 100, box: PxRect(50, 20, 600, 400))
        #expect(fit.toMap(350, 220) == MapPoint(100, 50))
        // Above the drawing and right of it: where the map would be, as a drag or a pinch there moves it
        let above = try #require(fit.toMap(350, 60))
        #expect(abs(above.x - 100) <= 1e-4)
        #expect(abs(above.y - -10.0 / 3) <= 1e-4)
        #expect(fit.toMap(650, 220) == MapPoint(200, 50))
        #expect(MapFit(frameW: 0, frameH: 100, box: PxRect(0, 0, 100, 100)).toMap(1, 1) == nil)
    }

    @Test func aFrameOrBoxWithNoSizeTakesNoTouch() {
        #expect(MapFit(frameW: 0, frameH: 100, box: PxRect(0, 0, 100, 100)).toFrame(10, 10) == nil)
        #expect(MapFit(frameW: 100, frameH: 100, box: PxRect(0, 0, 0, 100)).toFrame(0, 10) == nil)
    }

    @Test func aPinchIsWholeNotchesOf7PercentAndKeepsTheRest() {
        var notches = ZoomNotches()
        // 1.07 squared, and a little: two notches in
        #expect(notches.add(1.15) == 2)
        // A notch more, with the little left over kept
        #expect(notches.add(1.07) == 1)
        #expect(notches.add(1.0) == 0)
        // Pinched back by 1.07 cubed and a little: three out
        #expect(notches.add(0.8) == -3)
        #expect(notches.add(.nan) == 0)
        #expect(notches.add(0) == 0)
    }

    @Test func rectanglesMeetHoldAndMove() {
        let rect = PxRect(10, 20, 100, 50)
        #expect(rect.right == 110)
        #expect(rect.bottom == 70)
        #expect(rect.intersect(PxRect(60, 0, 100, 40)) == PxRect(60, 20, 50, 20))
        // Touching edges share nothing
        #expect(rect.intersect(PxRect(110, 20, 10, 10)) == nil)
        #expect(rect.contains(PxRect(10, 20, 100, 50)))
        #expect(!rect.contains(PxRect(10, 20, 100.5, 50)))
        #expect(rect.offset(-10, 5) == PxRect(0, 25, 100, 50))
    }
}
