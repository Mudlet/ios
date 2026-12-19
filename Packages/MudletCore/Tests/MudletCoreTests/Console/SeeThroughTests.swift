import Testing

@testable import MudletCore

// A control over the game's text: Android's seeThroughAlpha, without its animation
@Suite struct SeeThroughTests {
    @Test func atRestTheTextShowsThrough() {
        let alpha = SeeThrough.alpha(
            engaged: false, voiceOver: false, reduceTransparency: false, resting: SeeThrough.jumpResting)
        #expect(alpha == SeeThrough.jumpResting)
        #expect(alpha > 0 && alpha < 1)
    }

    @Test(arguments: [(true, false, false), (false, true, false), (false, false, true)])
    func opaqueWhileThePlayerIsAtItOrVoiceOverRunsOrTransparencyIsReduced(
        engaged: Bool, voiceOver: Bool, reduceTransparency: Bool
    ) {
        let alpha = SeeThrough.alpha(
            engaged: engaged, voiceOver: voiceOver, reduceTransparency: reduceTransparency,
            resting: SeeThrough.jumpResting)
        #expect(alpha == 1)
    }

    @Test func thePadOverTheTextLetsALittleMoreThroughThanTheJumpButtonAsOnAndroid() {
        // Android's PAD_OVER_TEXT_RESTING_ALPHA
        #expect(SeeThrough.padResting == 0.55)
        #expect(SeeThrough.padResting < SeeThrough.jumpResting)
    }
}
