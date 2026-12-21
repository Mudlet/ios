import Testing
@testable import MudletCore

/// Which of the console's lines are laid out whole, so a scroll to the newest ends at it
struct WholeLinesTests {
    private func from(added: Int) -> Int {
        var whole = WholeLines()
        whole.update(added: added, following: true)
        return whole.from
    }

    @Test func fewLinesAreAllWhole() {
        #expect(from(added: 0) == 0)
        #expect(from(added: 199) == 0)
    }

    @Test func aLongGamesNewestAreFromOneBatchToTwo() {
        #expect(from(added: 200) == 100)
        #expect(from(added: 299) == 100)
        #expect(from(added: 300) == 200)
        #expect(from(added: 36_050) == 35_900)
    }

    @Test func theyStayWhileThePlayerIsScrolledBack() {
        var whole = WholeLines()
        whole.update(added: 250, following: true)
        whole.update(added: 900, following: false)
        #expect(whole.from == 100)
        whole.update(added: 900, following: true)
        #expect(whole.from == 800)
    }

    @Test func butNoMoreThanTheMostThen() {
        var whole = WholeLines()
        whole.update(added: 250, following: true)
        whole.update(added: 1100, following: false)
        #expect(whole.from == 100)
        whole.update(added: 1101, following: false)
        #expect(whole.from == 1000)
    }

    @Test func aGameWithFewerLinesStartsAgain() {
        var whole = WholeLines()
        whole.update(added: 5000, following: true)
        whole.update(added: 40, following: false)
        #expect(whole.from == 0)
    }

    @Test func theyAreFoundByIdWhereLinesHaveGone() {
        var whole = WholeLines()
        whole.update(added: 200, following: true)
        #expect(whole.start(in: Array(0..<200)) == 100)
        #expect(whole.start(in: Array(50..<200)) == 50, "the oldest dropped")
        #expect(whole.start(in: [98, 99, 101, 150]) == 2, "a script deleted some")
        #expect(whole.start(in: [150, 151]) == 0)
        #expect(whole.start(in: [1, 2]) == 2)
        #expect(whole.start(in: []) == 0)
    }
}
