import Testing
@testable import MudletCore

/// What the console does for each line a game sends, and over its whole scrollback, takes time in proportion to the
/// work and no more, timed by the thread's own running so a busy runner does not fail it
struct ConsoleTimingTests {
    /// A fight's line, 89 UTF-16 units in four runs, one a link on every seventh line, with a box-drawing frame as a
    /// game's map or status draws
    static func fightLine(_ i: Int) -> ConsoleLine {
        let text = "│ The goblin #\(i % 100_000) hits you with a rusty dagger and you bleed. [HP 123/456 MP 78/90] │"
        let runs = [
            ColorRun(start: 0, length: 13, fg: 1),
            ColorRun(start: 13, length: 10, fg: ColorRun.rgb(0x33AA55), attributes: .bold),
            ColorRun(start: 23, length: 30, bg: 4, link: i % 7 == 0 ? i : 0),
            ColorRun(start: 53, length: 40, fg: 11, attributes: [.underline, .italic]),
        ]
        return ConsoleLine(text: text, runs: runs, time: Int64(i), lineId: Int64(i + 1))
    }

    static func scrollback(_ count: Int) -> [ConsoleLine] { (0..<count).map(fightLine) }

    @Test func aLineTakesAsLongToTakeInAtTheEndOfALongScrollbackAsAShortOne() {
        func takeIn(_ count: Int) -> () -> Void {
            {
                var lines: [ConsoleLine] = []
                var spans = 0
                for i in 0..<count {
                    let line = Self.fightLine(i)
                    let length = line.text.utf16.count
                    spans += ConsoleText.spans(line.runs, length: length).count + ConsoleLinks.linkSpans(line.runs, length: length).count
                    lines.append(line)
                }
                #expect(spans >= 4 * count)
            }
        }
        let ratio = growth(takeIn(5_000), takeIn(40_000))
        #expect(ratio < 24, "8 times the lines took \(ratio) times as long")
    }

    @Test func aScriptsEditOfANewLineTakesNoLongerForALongerScrollback() {
        var short = Self.scrollback(12_500)
        var long = Self.scrollback(100_000)
        // A trigger's replace() or deleteLine() on each of the newest lines, as a gag does
        func edit(_ lines: inout [ConsoleLine]) {
            let newest = Int64(lines.count)
            for back in 0..<200 {
                let update = LineUpdated(lineId: newest - Int64(back % 10), text: "gagged", deleted: back % 2 == 0)
                LineUpdates.applyLineUpdates(&lines, from: 0, updates: [update])
            }
        }
        let ratio = growth({ edit(&short) }, { edit(&long) })
        #expect(ratio < 3, "8 times the scrollback took \(ratio) times as long")
        #expect(long.last?.deleted == true)
    }

    @Test func aSearchTakesTimeInProportionToTheScrollback() {
        let short = Self.scrollback(5_000).map(\.text)
        let long = Self.scrollback(40_000).map(\.text)
        let ratio = growth(
            { #expect(ScrollbackSearch.nextMatchingLine(short, query: "dragon", from: short.count, up: true) == nil) },
            { #expect(ScrollbackSearch.nextMatchingLine(long, query: "dragon", from: long.count, up: true) == nil) }
        )
        #expect(ratio < 24, "8 times the lines took \(ratio) times as long")
    }

    // Against reading each line as the search does, by MudletCore's own folding, so both sides run in the test's
    // build: the standard library's own code runs optimized whatever the build, and against it an unoptimized build
    // with coverage, as the Simulator's tests, times the search at a hundred times as long
    @Test func aSearchTakesLittleLongerThanReadingTheText() {
        let texts = Self.scrollback(10_000).map(\.text)
        var read = 0
        let ratio = growth(
            { for text in texts { read += KotlinText.folded(text.utf16).count } },
            { #expect(ScrollbackSearch.nextMatchingLine(texts, query: "Dragon", from: texts.count, up: true) == nil) }
        )
        #expect(read > 0)
        #expect(ratio < 5, "searching took \(ratio) times as long as reading the lines")
    }
}
