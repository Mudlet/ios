import Testing

@testable import MudletCore

// The up and down buttons' walk through the history, newest first: Android's InputLine's HistoryPosition
@Suite struct HistoryPositionTests {
    private let history = ["look", "north", "kill rat"]

    @Test func theNewLineIsShownUntilTheFirstStepBack() {
        let at = HistoryPosition()
        #expect(at.shown(history) == "")
        #expect(at.canGoBack(history))
        #expect(!at.canGoForward)
        #expect(at.forward() == at, "nothing is newer than the new line")
    }

    @Test func stepsBackKeepWhatWasTypedAsTheDraft() {
        let first = HistoryPosition().back(history, typed: "kil")
        #expect(first == HistoryPosition(position: 0, draft: "kil"))
        #expect(first.shown(history) == "look")
        let second = first.back(history, typed: "look edited")
        #expect(second == HistoryPosition(position: 1, draft: "kil"), "only the new line's text is kept")
        #expect(second.shown(history) == "north")
    }

    @Test func theOldestIsAsFarBackAsItGoes() {
        let oldest = HistoryPosition(position: 2, draft: "x")
        #expect(!oldest.canGoBack(history))
        #expect(oldest.back(history, typed: "y") == oldest)
        #expect(!HistoryPosition().canGoBack([]), "an empty history has nothing to go back to")
    }

    @Test func stepsForwardEndOnTheDraft() {
        let back = HistoryPosition(position: 1, draft: "kil")
        let once = back.forward()
        #expect(once.shown(history) == "look")
        let twice = once.forward()
        #expect(twice == HistoryPosition(position: -1, draft: "kil"))
        #expect(twice.shown(history) == "kil")
    }

    @Test func aHistoryThatShrankShowsTheDraft() {
        #expect(HistoryPosition(position: 5, draft: "kil").shown(history) == "kil")
    }
}
