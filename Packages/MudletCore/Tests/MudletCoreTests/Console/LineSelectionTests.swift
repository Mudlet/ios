import Testing
@testable import MudletCore

/// Whole lines of the main console selected, copied and put on the command line
struct LineSelectionTests {
    // Lines 100 to 104 of a console that dropped its first hundred; 102 a script deleted
    private let lines = ["You hit the rat.", "", "deleted", "  The rat bites you.  ", "It dies."]
    private func line(_ i: Int) -> String? { i == 2 ? nil : lines[i] }

    private func copied(_ selection: LineSelection, most: Int = LineSelection.mostCopiedChars) -> String? {
        LineSelection.copiedLines(selection, firstLine: 100, count: lines.count, most: most, line: line)
    }

    @Test func aSelectionRunsFromEitherEndToTheOther() {
        let down = LineSelection(101, 103)
        let up = LineSelection(103, 101)
        for selection in [down, up] {
            #expect(selection.first == 101)
            #expect(selection.last == 103)
            #expect(selection.contains(102))
            #expect(!selection.contains(100))
            #expect(!selection.contains(104))
        }
        #expect(up.extendTo(100) == LineSelection(103, 100))
        #expect(up.extendTo(103) == LineSelection(103, 103))
    }

    @Test func linesAreJoinedAsDesktopCopiesThemWithALineFeedBetweenAndNoneAfterTheLast() {
        // A blank line stays, as desktop copies it; the spaces of a line are its own
        #expect(copied(LineSelection(100, 103)) == "You hit the rat.\n\n  The rat bites you.  ")
        #expect(copied(LineSelection(104, 104)) == "It dies.")
    }

    @Test func aDeletedLineIsLeftOutAndTheOrderIsTheConsolesWhicheverWayTheSelectionWent() {
        #expect(copied(LineSelection(104, 102)) == "  The rat bites you.  \nIt dies.")
        #expect(copied(LineSelection(102, 102)) == "")
    }

    @Test func onlyTheLinesStillKeptAreSelectedAndNoneWhenAllAreGone() {
        #expect(LineSelection(90, 101).indicesIn(firstLine: 100, count: lines.count) == 0..<2)
        #expect(LineSelection(103, 200).indicesIn(firstLine: 100, count: lines.count) == 3..<5)
        #expect(LineSelection.copiedLines(LineSelection(5, 101), firstLine: 100, count: lines.count, line: line) == "You hit the rat.\n")
        #expect(LineSelection(10, 99).indicesIn(firstLine: 100, count: lines.count).isEmpty)
        #expect(LineSelection(105, 110).indicesIn(firstLine: 100, count: lines.count).isEmpty)
        #expect(LineSelection(100, 100).indicesIn(firstLine: 100, count: 0).isEmpty)
    }

    @Test func textLongerThanTheMostIsNotGivenAtAll() {
        // "You hit the rat.\n\n  The rat bites you.  " is 40 characters
        #expect(copied(LineSelection(100, 103), most: 40)?.utf16.count == 40)
        #expect(copied(LineSelection(100, 103), most: 39) == nil)
        #expect(copied(LineSelection(100, 104), most: 40) == nil, "a cut short copy is never given")
    }

    @Test func theMostIsCountedInUTF16UnitsAsAndroidCountsIt() {
        // Two emoji of two units each, and the line feed between them
        let emoji = ["🐀", "🐀"]
        let selection = LineSelection(0, 1)
        #expect(LineSelection.copiedLines(selection, firstLine: 0, count: 2, most: 5) { emoji[$0] } == "🐀\n🐀")
        #expect(LineSelection.copiedLines(selection, firstLine: 0, count: 2, most: 4) { emoji[$0] } == nil)
    }

    @Test func selectAllTakesEveryLineKeptAndIsOfferedOnlyWhileSomeAreLeftOut() {
        #expect(LineSelection.allLines(firstLine: 100, count: lines.count) == LineSelection(100, 104))
        #expect(LineSelection.allLines(firstLine: 100, count: 0) == nil)
        func items(_ selection: LineSelection, oneTriggerLine: Bool = false) -> [SelectionItem] {
            LineSelection.selectionItems(selection, firstLine: 100, count: lines.count, oneTriggerLine: oneTriggerLine)
        }
        let all: [SelectionItem] = [.copy, .share, .selectAll, .toCommandLine]
        let allButSelectAll: [SelectionItem] = [.copy, .share, .toCommandLine]
        #expect(items(LineSelection(101, 104)) == all)
        #expect(items(LineSelection(100, 103)) == all)
        #expect(items(LineSelection(104, 100)) == allButSelectAll)
        // Lines the scrollback dropped since are not left out
        #expect(items(LineSelection(90, 200)) == allButSelectAll)
        #expect(items(LineSelection(102, 102), oneTriggerLine: true) == all + [.makeTrigger])
    }

    @Test func theCommandLineGetsTheLinesOnOneLine() throws {
        let text = try #require(copied(LineSelection(100, 103)))
        #expect(LineSelection.commandLineText(text) == "You hit the rat.    The rat bites you.  ")
        #expect(LineSelection.commandLineText("It dies.") == "It dies.")
        // A line feed after a carriage return is one Character in Swift, and still a space
        #expect(LineSelection.commandLineText("a\r\nb") == "a\r b")
    }

    @Test func theSpanOfTheSelectionIsItsDrawnLinesAndAnEdgeOfTheListForAnEndScrolledOut() {
        // Lines 3 to 7 drawn in a list 100 high, the first partly above its top and 5 deleted (no height)
        let drawn = [DrawnLine(3, top: -10, bottom: 20), DrawnLine(4, top: 20, bottom: 50), DrawnLine(5, top: 50, bottom: 50), DrawnLine(6, top: 50, bottom: 80), DrawnLine(7, top: 80, bottom: 110)]
        #expect(LineSelection.selectedSpan(4..<7, drawn: drawn, height: 100) == 20...80)
        #expect(LineSelection.selectedSpan(3..<4, drawn: drawn, height: 100) == 0...20)
        #expect(LineSelection.selectedSpan(7..<8, drawn: drawn, height: 100) == 80...100)
        #expect(LineSelection.selectedSpan(0..<5, drawn: drawn, height: 100) == 0...50)
        #expect(LineSelection.selectedSpan(6..<21, drawn: drawn, height: 100) == 50...100)
        #expect(LineSelection.selectedSpan(0..<21, drawn: drawn, height: 100) == 0...100)
        #expect(LineSelection.selectedSpan(0..<3, drawn: drawn, height: 100) == 0...0, "all above: the top")
        #expect(LineSelection.selectedSpan(8..<10, drawn: drawn, height: 100) == 100...100, "all below: the bottom")
        #expect(LineSelection.selectedSpan(0..<0, drawn: drawn, height: 100) == nil)
        #expect(LineSelection.selectedSpan(4..<7, drawn: [], height: 100) == nil)
    }

    @Test func aHandleDraggedTakesTheLineUnderItOrTheNearestPastEitherEndButNeverADeletedOne() {
        let drawn = [DrawnLine(3, top: -10, bottom: 20), DrawnLine(4, top: 20, bottom: 50), DrawnLine(5, top: 50, bottom: 50), DrawnLine(6, top: 50, bottom: 80)]
        #expect(LineSelection.lineUnder(-50, drawn: drawn) == 3)
        #expect(LineSelection.lineUnder(19, drawn: drawn) == 3)
        #expect(LineSelection.lineUnder(20, drawn: drawn) == 4)
        #expect(LineSelection.lineUnder(50, drawn: drawn) == 6)
        #expect(LineSelection.lineUnder(500, drawn: drawn) == 6)
        #expect(LineSelection.lineUnder(10, drawn: [DrawnLine(5, top: 50, bottom: 50)]) == nil)
        #expect(LineSelection.lineUnder(10, drawn: []) == nil)
    }

    @Test func aHandleNearAnEdgeScrollsThatWayFasterNearerTheEdge() {
        #expect(LineSelection.edgeScroll(y: 50, height: 100, edge: 10, most: 8) == 0)
        #expect(LineSelection.edgeScroll(y: 10, height: 100, edge: 10, most: 8) == 0)
        #expect(abs(LineSelection.edgeScroll(y: 5, height: 100, edge: 10, most: 8) - -4) <= 0.001)
        #expect(LineSelection.edgeScroll(y: -30, height: 100, edge: 10, most: 8) == -8)
        #expect(abs(LineSelection.edgeScroll(y: 95, height: 100, edge: 10, most: 8) - 4) <= 0.001)
        #expect(LineSelection.edgeScroll(y: 130, height: 100, edge: 10, most: 8) == 8)
        #expect(LineSelection.edgeScroll(y: 5, height: 100, edge: 0, most: 8) == 0)
    }
}
