import Testing
@testable import MudletCore

/// Desktop Mudlet's rules for feature callouts (TFeatureCallout.cpp), as CalloutRules keeps them, over a store in memory
struct CalloutRulesTests {
    private final class MemoryStore: CalloutStore {
        var dismissedIds = Set<String>()
        var counts: [String: Int] = [:]

        func dismissed(_ id: String) -> Bool { dismissedIds.contains(id) }

        func dismiss(_ id: String) { dismissedIds.insert(id) }

        func appearances(_ id: String) -> Int { counts[id] ?? 0 }

        func setAppearances(_ id: String, _ count: Int) { counts[id] = count }
    }

    private static let a = "gameSwitching"
    private static let b = "second"
    private static let c = "third"

    private let store = MemoryStore()

    /// A session that shows id and has it go unheeded, as a tap elsewhere does.
    private func ignoredIn(_ rules: CalloutRules, _ id: String) {
        #expect(rules.appear(id), "\(id) did not appear")
        rules.gone(id)
    }

    @Test func aNewCalloutAppearsOnceASession_andCountsTheAppearance() {
        let rules = CalloutRules(store: store)
        #expect(rules.due(Self.a))
        #expect(rules.appear(Self.a))
        #expect(rules.showing == Self.a)
        #expect(store.appearances(Self.a) == 1)
        rules.gone(Self.a)
        #expect(!rules.due(Self.a), "it showed again in its session")
        #expect(!rules.appear(Self.a))
        #expect(store.appearances(Self.a) == 1)
    }

    @Test func aDismissedCalloutNeverAppearsAgain_inThisSessionOrTheNext() {
        let rules = CalloutRules(store: store)
        #expect(rules.appear(Self.a))
        rules.dismiss(Self.a)
        rules.gone(Self.a)
        #expect(store.dismissed(Self.a))
        #expect(!CalloutRules(store: store).due(Self.a))

        // Reached another way before it ever showed
        rules.dismiss(Self.b)
        #expect(!CalloutRules(store: store).appear(Self.b))
        #expect(store.appearances(Self.b) == 0)
    }

    @Test func anIgnoredCalloutStopsAfterFiveAppearances() {
        for _ in 0..<CalloutRules.maximumAppearances { ignoredIn(CalloutRules(store: store), Self.a) }
        #expect(store.appearances(Self.a) == 5)
        #expect(!CalloutRules(store: store).due(Self.a), "it appeared a sixth time")
        #expect(!store.dismissed(Self.a))
    }

    @Test func atMostTwoDifferentCalloutsASession() {
        let rules = CalloutRules(store: store)
        ignoredIn(rules, Self.a)
        ignoredIn(rules, Self.b)
        #expect(!rules.appear(Self.c), "a third callout appeared in one session")
        #expect(store.appearances(Self.c) == 0)
        #expect(CalloutRules(store: store).appear(Self.c))
    }

    @Test func oneCalloutAtATime() {
        let rules = CalloutRules(store: store)
        #expect(rules.appear(Self.a))
        #expect(!rules.due(Self.b), "a second callout appeared over the first")
        #expect(!rules.appear(Self.b))
        rules.gone(Self.b)
        #expect(rules.showing == Self.a, "another's going took the first's place")
        rules.gone(Self.a)
        #expect(rules.appear(Self.b))
    }
}
