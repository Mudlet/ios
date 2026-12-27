import MudletCore
import Testing

@testable import Mudlet

struct SelectedLinesTests {
    private func lines(_ texts: [(Int, String)]) -> [Mudlet.ConsoleLine] {
        texts.map { Mudlet.ConsoleLine(id: $0.0, text: $0.1, runs: [], isPrompt: false, lineId: Int64($0.0), time: 0) }
    }

    @Test func aDeletedLineIsLeftOutOfTheCopy() {
        let all = lines([(4, "one"), (5, "two"), (7, "four"), (8, "five")])
        let picked = SelectedLines(all, LineSelection(7, 5))
        #expect(picked.lines.map(\.text) == ["two", "four"])
        #expect(picked.text == "two\nfour")
    }

    @Test func thePromptNotEndedIsTheLineAfterTheLastAdded() {
        let all = lines([(4, "one"), (5, "two")])
        let tail = Mudlet.ConsoleLine(id: -1, text: "HP 10>", runs: [], isPrompt: true, lineId: 0, time: 0)
        let shown = SelectedLines.shown(all, tail: tail, linesAdded: 7)
        #expect(shown.map(\.id) == [4, 5, 7])
        #expect(SelectedLines(shown, LineSelection(5, 7)).text == "two\nHP 10>")
        #expect(SelectedLines.shown(all, tail: nil, linesAdded: 7).map(\.id) == [4, 5])
    }

    @Test func tooMuchTextIsNotCopied() {
        let long = String(repeating: "x", count: LineSelection.mostCopiedChars)
        let all = lines([(0, long), (1, "y")])
        #expect(SelectedLines(all, LineSelection(0, 0)).text == long)
        #expect(SelectedLines(all, LineSelection(0, 1)).text == nil)
    }

    @Test func selectAllIsOfferedUntilEveryLineIsSelected() {
        let all = lines([(2, "a"), (3, "b"), (5, "c")])
        let picked = SelectedLines(all, nil)
        #expect(picked.items(nil) == [.selectAll])
        #expect(picked.items(LineSelection(3, 3)) == [.copy, .share, .selectAll, .toCommandLine])
        #expect(picked.all == LineSelection(2, 5))
        #expect(picked.items(LineSelection(5, 2)) == [.copy, .share, .toCommandLine])
        #expect(SelectedLines([], nil).items(nil).isEmpty)
    }

    @Test func aTriggerIsOfferedForOneLineThatReadsText() {
        // The line numbered 3 is deleted
        let all = lines([(2, "You see a lantern."), (4, "  "), (5, "It flickers.")])
        func offered(_ selection: LineSelection) -> Bool {
            SelectedLines(all, selection).items(selection).contains(.makeTrigger)
        }
        #expect(offered(LineSelection(2, 2)))
        #expect(offered(LineSelection(2, 3)), "one of the two is deleted")
        #expect(!offered(LineSelection(4, 4)), "blank, it matches nothing")
        #expect(!offered(LineSelection(2, 5)))
    }

    @Test func aSelectionWhoseLinesAreGoneHasNone() {
        let all = lines([(9, "later")])
        #expect(SelectedLines(all, LineSelection(2, 5)).lines.isEmpty)
    }

    @Test func aSelectionIsCutBackToTheLinesThatAreLeft() {
        #expect(LineSelection(5, 7).cut(to: 7) == LineSelection(5, 7))
        #expect(LineSelection(5, 7).cut(to: 6) == LineSelection(5, 6))
        #expect(LineSelection(7, 5).cut(to: 6) == LineSelection(6, 5))
        #expect(LineSelection(7, 7).cut(to: 6) == nil)
        var drag = MouseSelection(from: 0, to: 0)
        #expect(drag.cut(to: 6, left: nil) != nil, "the line it began on is not known yet")
        drag.anchor = 7
        #expect(drag.cut(to: 7, left: LineSelection(7, 7))?.anchor == 7)
        #expect(drag.cut(to: 6, left: LineSelection(6, 5))?.anchor == 6)
        #expect(drag.cut(to: 6, left: nil) == nil, "it does not go on from the line above")
    }

    @Test func aDragBeganWhereTheTextUnderTheButtonIsNow() {
        let drag = MouseSelection(from: 100, to: 130, pressedAt: .init(offset: 400, first: 3))
        #expect(drag.began(at: .init(offset: 400, first: 3)) == 100)
        #expect(drag.began(at: .init(offset: 440, first: 3)) == 60)
        // The oldest lines dropped meanwhile
        #expect(drag.began(at: .init(offset: 10, first: 54)) == 100)
        #expect(drag.began(at: .init(offset: 9000, first: 3, space: 8600)) == 100, "other space above the newest")
        #expect(drag.began(at: nil) == 100)
    }
}
