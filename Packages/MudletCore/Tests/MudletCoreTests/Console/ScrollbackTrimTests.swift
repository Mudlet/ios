import Testing
@testable import MudletCore

/// The lines the game screen keeps of a game's text, and how the oldest go
struct ScrollbackTrimTests {
    @Test func theScreenKeepsTheGamesScrollbackLength() {
        #expect(ScrollbackTrim.maxLines(length: 10_000, useMost: false, deviceMost: 36_000) == 10_000)
        #expect(ScrollbackTrim.maxLines(length: 25_000, useMost: false, deviceMost: 36_000) == 25_000)
    }

    @Test func asFarAsTheDeviceKeepsLines() {
        #expect(ScrollbackTrim.maxLines(length: 100_000, useMost: false, deviceMost: 36_000) == 36_000)
        #expect(ScrollbackTrim.maxLines(length: 10_000, useMost: true, deviceMost: 36_000) == 36_000)
    }

    @Test func neverFewerThanTheScreenAlwaysKept() {
        #expect(ScrollbackTrim.maxLines(length: 100, useMost: false, deviceMost: 36_000) == ScrollbackBudget.least)
        #expect(ScrollbackTrim.maxLines(length: 0, useMost: false, deviceMost: 0) == ScrollbackBudget.least)
    }

    @Test func linesPastTheMostStayUntilABatchHasCome() {
        #expect(ScrollbackTrim.excess(kept: 2000 + ScrollbackTrim.batch, most: 2000) == 0)
    }

    @Test func thenTheOldestGoDownToTheMost() {
        #expect(ScrollbackTrim.excess(kept: 2001 + ScrollbackTrim.batch, most: 2000) == ScrollbackTrim.batch + 1)
    }

    @Test func aLowerLengthDropsAtOnceWhatItNoLongerKeeps() {
        #expect(ScrollbackTrim.excess(kept: 10_000, most: 2000) == 8000)
    }

    @Test func fewerLinesThanTheMostAllStay() {
        #expect(ScrollbackTrim.excess(kept: 10, most: 2000) == 0)
        #expect(ScrollbackTrim.excess(kept: 0, most: 2000) == 0)
    }
}
