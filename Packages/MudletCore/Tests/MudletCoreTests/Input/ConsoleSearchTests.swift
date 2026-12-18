import Testing

@testable import MudletCore

// The search bar's steps, apart from the bar: Android's ConsoleSearchTest (instrumented)
@Suite struct ConsoleSearchTests {
    private let lines = ["You hit the rat.", "A bat bites you.", "The rat bites you."]

    @Test func theBarCountsTheMatchesStepsUpAndDownAsDesktops() {
        var search = ConsoleSearch()
        search.queryChanged("RAT")
        #expect(search.matchingLines(lines) == 2)
        #expect(ScrollbackSearch.matchStarts(lines[0], query: search.query) == [12], "drawn as desktop draws a match")

        // Lines numbered 1 to 3, as the session numbers them
        search.step(lines, linesAdded: 3, up: true)
        #expect(search.found == 2 && !search.exhausted)
        search.step(lines, linesAdded: 3, up: true)
        #expect(search.found == 0 && !search.exhausted)
        search.step(lines, linesAdded: 3, up: true)
        #expect(search.exhausted)
        search.step(lines, linesAdded: 3, up: false)
        #expect(search.found == 2 && !search.exhausted)
    }
}
