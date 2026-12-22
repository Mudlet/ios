import Foundation
import Testing

@testable import Mudlet

// One callout at a time, Got it or the feature reached another way ending it for good, and a UI test's run starting
// afresh
@MainActor struct FeatureCalloutsTests {
    private let defaults: UserDefaults

    init() throws {
        let name = "FeatureCalloutsTests.\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    @Test func aCalloutShowsAloneAndLeaves() {
        let callouts = FeatureCallouts(defaults: defaults)
        #expect(callouts.free(for: .gameSwitching))
        #expect(callouts.appear(.gameSwitching))
        #expect(callouts.showing == .gameSwitching)
        callouts.gone(.gameSwitching)
        #expect(callouts.showing == nil)
        // Once a run
        #expect(!callouts.appear(.gameSwitching))
        #expect(FeatureCallouts(defaults: defaults).appear(.gameSwitching))
    }

    @Test func theSwitchingCalloutTeachesTheSwipe_orWithVoiceOverTheActions() {
        #expect(String(localized: Feature.gameSwitching.body(voiceOver: false)).contains("Swipe the game's name"))
        let spoken = String(localized: Feature.gameSwitching.body(voiceOver: true))
        #expect(spoken.contains("actions for the next and the previous game"))
        #expect(!spoken.contains("Swipe"), "VoiceOver takes it for itself")
    }

    @Test func dismissingEndsItForGood() {
        let callouts = FeatureCallouts(defaults: defaults)
        callouts.dismiss(.gameSwitching)
        #expect(callouts.dismissed(.gameSwitching))
        let later = FeatureCallouts(defaults: defaults)
        #expect(later.dismissed(.gameSwitching))
        #expect(!later.appear(.gameSwitching))
        #expect(defaults.bool(forKey: "callout:gameSwitching:dismissed"))
    }

    @Test func aUITestsRunStartsAfresh() {
        FeatureCallouts(defaults: defaults).dismiss(.gameSwitching)
        defaults.set(true, forKey: "resetForUITests")
        let callouts = FeatureCallouts(defaults: defaults)
        #expect(!callouts.dismissed(.gameSwitching))
        #expect(callouts.appear(.gameSwitching))
    }
}
