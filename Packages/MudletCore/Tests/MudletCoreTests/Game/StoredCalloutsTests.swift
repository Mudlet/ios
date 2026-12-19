import MudletCore
import Testing

struct StoredCalloutsTests {
    private let store = MemorySettingsStore()

    @Test func whatThePlayerDidIsKeptUnderAndroidsKeys() {
        let callouts = StoredCallouts(store: store)
        #expect(!callouts.dismissed("gameSwitching"))
        #expect(callouts.appearances("gameSwitching") == 0)
        callouts.setAppearances("gameSwitching", 3)
        callouts.dismiss("gameSwitching")
        #expect(store.values["callout:gameSwitching:shown"] as? Int == 3)
        #expect(store.values["callout:gameSwitching:dismissed"] as? Bool == true)
        let later = StoredCallouts(store: store)
        #expect(later.dismissed("gameSwitching"))
        #expect(later.appearances("gameSwitching") == 3)
    }

    @Test func theRulesKeepTheirCountsAcrossSessions() {
        for _ in 0..<CalloutRules.maximumAppearances {
            let session = CalloutRules(store: StoredCallouts(store: store))
            #expect(session.appear("gameSwitching"))
            session.gone("gameSwitching")
        }
        #expect(!CalloutRules(store: StoredCallouts(store: store)).appear("gameSwitching"))
    }

    @Test func aResetStartsAfresh() {
        let callouts = StoredCallouts(store: store)
        callouts.setAppearances("gameSwitching", 5)
        callouts.dismiss("gameSwitching")
        callouts.reset(["gameSwitching"], dismissed: false)
        #expect(!callouts.dismissed("gameSwitching"))
        #expect(callouts.appearances("gameSwitching") == 0)
        callouts.reset(["gameSwitching"], dismissed: true)
        #expect(callouts.dismissed("gameSwitching"))
    }
}
