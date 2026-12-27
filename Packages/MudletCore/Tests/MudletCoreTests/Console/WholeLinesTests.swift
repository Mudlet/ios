import Testing

@testable import MudletCore

/// Which of the console's lines are laid out whole, so a scroll to the newest ends at it
struct WholeLinesTests {
    private var whole = WholeLines()

    @Test mutating func fewLinesAreAllWhole() {
        #expect(whole.among([], following: true) == 0..<0)
        #expect(whole.among(0..<1, following: true) == 0..<1)
        #expect(whole.among(0..<199, following: true) == 0..<199)
    }

    @Test mutating func aLongGamesNewestAreFromOneBatchToTwo() {
        #expect(whole.among(0..<200, following: true) == 100..<200)
        #expect(whole.among(0..<299, following: true) == 100..<299)
        #expect(whole.among(0..<300, following: true) == 200..<300)
        #expect(whole.among(0..<36_050, following: true) == 35_950..<36_050)
    }

    // Small text on an iPad's whole screen
    @Test mutating func theyFillAViewOfMoreRowsThanABatch() {
        #expect(whole.among(0..<500, following: true, filling: 150) == 350..<500)
        #expect(whole.among(0..<649, following: true, filling: 150) == 350..<649)
        #expect(whole.among(0..<650, following: true, filling: 150) == 500..<650)
        #expect(whole.among(0..<650, following: true, filling: 180) == 470..<650)
        #expect(whole.among(0..<650, following: true, filling: 40) == 470..<650)
    }

    @Test mutating func aConsoleOpenedScrolledBackHasItsNewestWhole() {
        #expect(whole.among(0..<5000, following: false) == 4900..<5000)
    }

    // A line being read would have its view made again, and hundreds more laid out whole would slow each zoom
    @Test mutating func theyStayWhileThePlayerIsScrolledBack() {
        _ = whole.among(0..<250, following: true)
        #expect(whole.among(0..<260, following: false) == 150..<250)
        #expect(whole.among(0..<30_000, following: false) == 150..<250)
        #expect(whole.among(0..<30_000, following: true) == 29_900..<30_000)
    }

    @Test mutating func theyAreTheSameLinesOnceTheOldestAreDropped() {
        _ = whole.among(0..<250, following: true)
        let kept = Array(120..<400)
        #expect(kept[whole.among(kept, following: false)] == Array(150..<250)[...])
        let later = Array(300..<700)
        #expect(whole.among(later, following: false).isEmpty)
    }

    @Test mutating func aScriptThatDeletesMostLinesLeavesABatchWhole() {
        // One line in twenty kept
        var kept: [Int] = []
        for id in 0..<10_000 where id.isMultiple(of: 20) {
            kept.append(id)
            let lines = whole.among(kept, following: true)
            #expect(lines.upperBound == kept.count)
            #expect(lines.count >= min(kept.count, WholeLines.batch))
            #expect(lines.count < 2 * WholeLines.batch)
        }
    }

    @Test mutating func aScriptThatDeletesTheNewestLeavesABatchWhole() {
        #expect(whole.among(0..<300, following: true) == 200..<300)
        #expect(whole.among(0..<205, following: true) == 105..<205)
    }

    @Test mutating func aGameWithFewerLinesStartsAgain() {
        _ = whole.among(0..<5000, following: true)
        #expect(whole.among(0..<40, following: false) == 0..<40)
    }

    @Test mutating func clearedLinesStartAgain() {
        _ = whole.among(0..<5000, following: true)
        #expect(whole.among([], following: false) == 0..<0)
        #expect(whole.among(Array(5000..<5003), following: true) == 0..<3)
    }
}
