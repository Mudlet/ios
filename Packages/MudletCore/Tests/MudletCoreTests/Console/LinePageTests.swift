import Testing

@testable import MudletCore

/// The pages of ten the console gives its list
struct LinePageTests {
    @Test func aPageHoldsItsLinesWhateverElseIsKept() {
        #expect(LinePage(of: 0) == LinePage(number: 0))
        #expect(LinePage(of: 9) == LinePage(number: 0))
        #expect(LinePage(of: 10) == LinePage(number: 1))
        #expect(LinePage(number: 1).places(in: 0..<25) == 10..<20)
        #expect(LinePage(number: 2).places(in: 0..<25) == 20..<25)
        // The oldest are dropped, and a script deleted 21 and 22
        let kept = [17, 18, 19, 20, 23, 24]
        #expect(LinePage(number: 1).places(in: kept) == 0..<3)
        #expect(LinePage(number: 2).places(in: kept) == 3..<6)
    }

    @Test func aPageWhoseLinesAreGoneIsEmpty() {
        #expect(LinePage(number: 1).places(in: [3, 4, 30]).isEmpty)
        #expect(LinePage(number: 0).places(in: [] as [Int]).isEmpty)
    }

    @Test func theWholeLinesPagesComeBetweenTheOlderAndTheNewer() {
        let parts = LinePage.parts(of: 0..<100, whole: 45..<72)
        #expect(parts.older == 0..<4)
        #expect(parts.whole == 4..<8)
        #expect(parts.newer == 8..<10)
        let following = LinePage.parts(of: 0..<101, whole: 50..<101)
        #expect(following.older == 0..<5)
        #expect(following.whole == 5..<11)
        #expect(following.newer.isEmpty)
    }

    // Every line is on one page of one part, once, whatever is dropped and deleted
    @Test func everyLineIsOnOnePage() {
        var whole = WholeLines()
        for first in stride(from: 0, to: 600, by: 37) {
            let ids = (first..<first + 500).filter { !$0.isMultiple(of: 7) && !(320..<345).contains($0) }
            for following in [true, false] {
                let parts = LinePage.parts(of: ids, whole: whole.among(ids, following: following))
                let shown = [parts.older, parts.whole, parts.newer].flatMap { $0 }
                    .flatMap { ids[LinePage(number: $0).places(in: ids)] }
                #expect(shown == ids)
            }
        }
    }

    @Test func noLinesHaveNoPages() {
        let parts = LinePage.parts(of: [] as [Int], whole: 0..<0)
        #expect(parts.older.isEmpty && parts.whole.isEmpty && parts.newer.isEmpty)
    }

    @Test func linesKeptThatAreAllNewerThanTheWholeOnesAreAllShown() {
        let parts = LinePage.parts(of: Array(300..<330), whole: 0..<0)
        #expect(parts.older.isEmpty && parts.whole.isEmpty)
        #expect(parts.newer == 30..<33)
    }

    // A player scrolled back keeps the views being read where they are
    @Test func theOlderAndTheNewerKeepTheirPartOnceAScriptDeletesTheWholeLines() {
        var whole = WholeLines()
        _ = whole.among(0..<200, following: true)
        let ids = Array(0..<100) + Array(200..<250)
        let parts = LinePage.parts(of: ids, whole: whole.among(ids, following: false))
        #expect(parts.older == 0..<20)
        #expect(parts.whole.isEmpty)
        #expect(parts.newer == 20..<25)
    }
}
