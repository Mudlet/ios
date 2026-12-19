import Testing

@testable import MudletCore

// How a script's console view follows its text: Android's ScriptWindowsArea's ConsoleWindow
@Suite struct ConsoleFollowTests {
    private func text(first: Int, count: Int) -> WindowText {
        WindowText(lineCount: first + count, first: first, rows: (0..<count).map { WindowText.Row(text: "\(first + $0)") })
    }

    @Test func theNewestRowsIDChangesOnceTheRowsSentAreCapped() {
        let capped = text(first: 700, count: WindowText.recentRows)
        let next = text(first: 701, count: WindowText.recentRows)
        #expect(capped.lastRowID == 999)
        #expect(next.lastRowID == 1000, "a new row, though the count is the same")
        #expect(next.rowIDs == 701..<1001, "each row keeps its number in the console")
        #expect(next.row(1000).text == "1000")
        #expect(text(first: 0, count: 0).lastRowID == nil)
    }

    @Test func theRowAtTheTopIsKeptAsRowsComeAndGoAndAsMudletNumbersThemAnew() {
        let rows = text(first: 701, count: WindowText.recentRows)
        #expect(rows.rowKept(atTop: 750, from: 700) == 750, "the same row")
        #expect(rows.rowKept(atTop: 700, from: 700) == 701, "dropped off: the oldest left")
        let trimmed = text(first: 8701, count: WindowText.recentRows)
        #expect(trimmed.rowKept(atTop: 9750, from: 9700) == 8751, "1000 lines trimmed, give or take the one that came")
        let cleared = text(first: 0, count: 3)
        #expect(cleared.rowKept(atTop: 750, from: 700) == 2, "cleared: the newest")
        #expect(text(first: 0, count: 0).rowKept(atTop: 750, from: 700) == 0)
    }

    @Test func aScriptsScrollBackIsARowOnlyWhileItIsAmongTheRowsSent() {
        let rows = text(first: 700, count: WindowText.recentRows)
        #expect(rows.rowID(scrolledBackTo: 750) == 750)
        #expect(rows.rowID(scrolledBackTo: 699) == nil, "older than the rows sent")
        #expect(rows.rowID(scrolledBackTo: 1000) == nil)
        #expect(rows.rowID(scrolledBackTo: nil) == nil)
    }

    @Test func onlyThePlayersScrollAndTheScriptsDecideWhetherNewRowsAreFollowed() {
        var follow = ConsoleFollow()
        let rows = text(first: 0, count: 50)
        #expect(follow.target(in: text(first: 0, count: 5)) == 4)
        follow.playerScrollStarted(rows, contentHeight: 1000)
        follow.playerScrolled(rows, top: 500, visibleHeight: 400, contentHeight: 1000)
        #expect(follow.target(in: text(first: 0, count: 6)) == nil, "not pulled back down while scrolled up")
        follow.playerScrollStarted(rows, contentHeight: 1000)
        follow.playerScrolled(rows, top: 599.5, visibleHeight: 400, contentHeight: 1000)
        #expect(follow.target(in: text(first: 0, count: 7)) == 6, "within a point of the end")
        follow.scriptScrolled(backTo: 2)
        #expect(follow.target(in: text(first: 0, count: 8)) == nil)
        follow.scriptScrolled(backTo: nil)
        #expect(follow.target(in: text(first: 0, count: 8)) == 7)
        #expect(follow.target(in: nil) == nil)
    }

    @Test func newRowsAreNotFollowedWhileThePlayerScrolls() {
        var follow = ConsoleFollow()
        follow.playerScrollStarted(text(first: 0, count: 50), contentHeight: 1000)
        #expect(follow.target(in: text(first: 0, count: 5)) == nil, "not pulled back while dragging up")
        follow.playerScrolled(text(first: 0, count: 50), top: 600, visibleHeight: 400, contentHeight: 1000)
        #expect(follow.target(in: text(first: 0, count: 6)) == 5)
    }

    @Test func aFlingCaughtAndDraggedOnIsOneScroll() {
        var follow = ConsoleFollow()
        follow.playerScrollStarted(text(first: 0, count: 50), contentHeight: 1000)
        follow.playerScrollStarted(text(first: 0, count: 51), contentHeight: 1020)
        follow.playerScrolled(text(first: 0, count: 52), top: 600, visibleHeight: 400, contentHeight: 1040)
        #expect(follow.following, "both rows that came since the fling began")
    }

    @Test func aScrollToTheEndReachesRowsThatCameWrapped() {
        var follow = ConsoleFollow()
        follow.playerScrollStarted(text(first: 0, count: 50), contentHeight: 1000)
        follow.playerScrolled(text(first: 0, count: 52), top: 600, visibleHeight: 400, contentHeight: 1120)
        #expect(follow.following, "two rows of three lines each came")
    }

    @Test func aScriptsScrollToTheEndWaitsForThePlayersScrollToEnd() {
        var follow = ConsoleFollow()
        follow.scriptScrolled(backTo: 5)
        follow.playerScrollStarted(text(first: 0, count: 50), contentHeight: 1000)
        follow.scriptScrolled(backTo: nil)
        #expect(follow.target(in: text(first: 0, count: 51)) == nil, "not pulled down under the player's finger")
        follow.playerScrolled(text(first: 0, count: 51), top: 0, visibleHeight: 400, contentHeight: 1020)
        #expect(!follow.following, "the player's scroll ended away from the end")
    }

    @Test func aScriptsRowIsShownOnlyUntilThePlayerScrolls() {
        var follow = ConsoleFollow()
        #expect(!follow.showsScriptsRow)
        follow.scriptScrolled(backTo: 750)
        #expect(follow.showsScriptsRow)
        follow.playerScrollStarted(text(first: 0, count: 50), contentHeight: 1000)
        follow.playerScrolled(text(first: 0, count: 50), top: 0, visibleHeight: 400, contentHeight: 1000)
        #expect(!follow.showsScriptsRow, "the player scrolled elsewhere")
        follow.scriptScrolled(backTo: 700)
        follow.scriptScrolled(backTo: nil)
        #expect(!follow.showsScriptsRow)
    }

    @Test func aScriptsRowNumberedAnewByMudletsTrimIsNoNewScroll() {
        typealias Scroll = ConsoleFollow.ScriptScroll
        var follow = ConsoleFollow()
        func scrolled(_ old: Scroll, _ new: Scroll) -> Bool { follow.scriptScrolled(from: old, to: new) }
        #expect(!scrolled(Scroll(row: nil, first: 9700), Scroll(row: nil, first: 9700)), "as it starts, at the end")
        #expect(!scrolled(Scroll(row: nil, first: 9700), Scroll(row: nil, first: 9701)), "a new row")
        #expect(scrolled(Scroll(row: nil, first: 9701), Scroll(row: 9800, first: 9701)))
        #expect(!follow.following)
        follow.playerScrollStarted(text(first: 9701, count: 300), contentHeight: 6000)
        follow.playerScrolled(text(first: 9701, count: 300), top: 5600, visibleHeight: 400, contentHeight: 6000)
        #expect(follow.following, "the player scrolled to the end")
        #expect(!scrolled(Scroll(row: 9800, first: 9701), Scroll(row: 8800, first: 8702)), "trimmed")
        #expect(follow.following)
        #expect(!follow.showsScriptsRow)
        #expect(scrolled(Scroll(row: 8800, first: 8702), Scroll(row: 8900, first: 8702)))
        #expect(follow.showsScriptsRow)
        #expect(scrolled(Scroll(row: 8900, first: 8702), Scroll(row: 10, first: 0)), "cleared, then scrolled back")
        var again = ConsoleFollow()
        let starts = again.scriptScrolled(from: Scroll(row: 10, first: 0), to: Scroll(row: 10, first: 0))
        #expect(starts, "as it starts")
        #expect(again.showsScriptsRow)
    }

    @Test func aScriptsRowIsNotShownUnderThePlayersScroll() {
        var follow = ConsoleFollow()
        follow.playerScrollStarted(text(first: 0, count: 50), contentHeight: 1000)
        follow.scriptScrolled(backTo: 500)
        #expect(!follow.showsScriptsRow, "the player's scroll comes after it")
        follow.playerScrolled(text(first: 0, count: 50), top: 0, visibleHeight: 400, contentHeight: 1000)
        #expect(!follow.showsScriptsRow)
        #expect(!follow.following)
    }

    @Test func aScrollIsUnderWayFromItsStartToItsEnd() {
        var follow = ConsoleFollow()
        #expect(!follow.scrolling)
        follow.playerScrollStarted(text(first: 0, count: 0), contentHeight: 0)
        #expect(follow.scrolling, "though there are no rows")
        follow.playerScrolled(text(first: 0, count: 0), top: 0, visibleHeight: 400, contentHeight: 0)
        #expect(!follow.scrolling)
        #expect(follow.following)
    }

    // Rows 20 points tall
    @Test func aScrollToTheEndReachesTheRowsThatCameDuringIt() {
        var follow = ConsoleFollow()
        follow.playerScrollStarted(text(first: 0, count: 50), contentHeight: 1000)
        follow.playerScrolled(text(first: 0, count: 52), top: 600, visibleHeight: 400, contentHeight: 1040)
        #expect(follow.following, "two rows came as it decelerated")
        follow.playerScrollStarted(text(first: 0, count: 50), contentHeight: 1000)
        follow.playerScrolled(text(first: 0, count: 52), top: 500, visibleHeight: 400, contentHeight: 1040)
        #expect(!follow.following)
        follow.playerScrollStarted(text(first: 0, count: 5), contentHeight: 100)
        follow.playerScrolled(text(first: 0, count: 5), top: 0, visibleHeight: 400, contentHeight: 100)
        #expect(follow.following, "content shorter than the view")
    }

    @Test func aScrollToTheEndOfCappedRowsReachesTheRowsThatCameDuringIt() {
        var follow = ConsoleFollow()
        let capped = WindowText.recentRows
        follow.playerScrollStarted(text(first: 700, count: capped), contentHeight: 6000)
        follow.playerScrolled(text(first: 702, count: capped), top: 5560, visibleHeight: 400, contentHeight: 6000)
        #expect(follow.following, "two rows came, as two went, and the row at the top held the view")
        follow.playerScrollStarted(text(first: 700, count: capped), contentHeight: 6000)
        follow.playerScrolled(text(first: 702, count: capped), top: 5500, visibleHeight: 400, contentHeight: 6000)
        #expect(!follow.following)
    }
}
