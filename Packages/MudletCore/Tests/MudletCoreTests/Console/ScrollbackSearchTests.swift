import Testing
@testable import MudletCore

/// The search of the main console's scrollback
struct ScrollbackSearchTests {
    private let lines = ["You hit the RAT.", "A bat bites you.", "Nothing here.", "The rat bites you."]

    @Test func matchesIgnoreCaseAndMayOverlapAsDesktopFindsThem() {
        #expect(ScrollbackSearch.matchStarts(lines[0], query: "rat") == [12])
        #expect(ScrollbackSearch.matchStarts(lines[3], query: "RAT") == [4])
        #expect(ScrollbackSearch.matchStarts("aaa", query: "aa") == [0, 1])
        #expect(ScrollbackSearch.matchStarts("aaa", query: "") == [])
    }

    @Test func matchesThatOverlapOrTouchAreOneStretchAndEachTakesItsCharactersWhole() {
        #expect(ScrollbackSearch.matchedRanges("A rat, a RAT", query: "rat") == [2..<5, 9..<12])
        #expect(ScrollbackSearch.matchedRanges("banana", query: "ana") == [1..<6])
        #expect(ScrollbackSearch.matchedRanges("abab c ab", query: "ab") == [0..<4, 7..<9])
        #expect(ScrollbackSearch.matchedRanges("abc", query: "") == [])
        #expect(ScrollbackSearch.matchedRanges("abc", query: "x") == [])
        // The thumb and its skin tone are one character of four units, found by either of its halves
        #expect(ScrollbackSearch.matchedRanges("a👍🏽b", query: "👍") == [1..<5])
        #expect(ScrollbackSearch.matchedRanges("a👍🏽b", query: "🏽") == [1..<5])
        #expect(ScrollbackSearch.matchedRanges("e\u{301}x", query: "e") == [0..<2])
        // Wide characters, a unit each
        #expect(ScrollbackSearch.matchedRanges("北の森へ", query: "の森") == [1..<3])
    }

    @Test func whatTheGameConcealsIsNotMarked() {
        let hidden = ColorRun(start: 5, length: 6, attributes: .concealed)
        #expect(ScrollbackSearch.matchedRanges("open secret door", runs: [hidden], query: "secret") == [])
        // Nor what is found only with some of it
        #expect(ScrollbackSearch.matchedRanges("open secret door", runs: [hidden], query: "t door") == [])
        #expect(ScrollbackSearch.matchedRanges("open secret door", runs: [hidden], query: "door") == [12..<16])
        #expect(ScrollbackSearch.matchedRanges("open secret door", runs: [hidden], query: " ") == [4..<5, 11..<12])
        let link = LinkSpan(link: 1, start: 5, end: 11)
        #expect(ScrollbackSearch.matchedRanges("open secret door", hidden: [link], query: "e") == [2..<3])
        // A run past the line's end, and two of no text
        for past in [(5, Int.max), (.max, .max), (5, -3)].map({ ColorRun(start: $0, length: $1, attributes: .concealed) }) {
            let found = ScrollbackSearch.matchedRanges("open secret", runs: [past], query: "e")
            #expect(found == (past.length == .max && past.start == 5 ? [2..<3] : [2..<3, 6..<7, 9..<10]))
        }
    }

    @Test func theFirstSearchUpStartsAtTheBottomAndEachNextGoesOnFromTheLast() throws {
        let bottom = try #require(ScrollbackSearch.nextMatchingLine(lines, query: "rat", from: lines.count, up: true))
        #expect(bottom == 3)
        #expect(ScrollbackSearch.nextMatchingLine(lines, query: "rat", from: bottom, up: true) == 0)
        #expect(ScrollbackSearch.nextMatchingLine(lines, query: "rat", from: 0, up: true) == nil, "nothing above the top match")
        #expect(ScrollbackSearch.nextMatchingLine(lines, query: "rat", from: 0, up: false) == 3)
        #expect(ScrollbackSearch.nextMatchingLine(lines, query: "rat", from: 3, up: false) == nil, "nothing below the bottom match")
    }

    @Test func aStartPastEitherEndIsClampedAndNoQueryOrNoLinesFindNothing() {
        #expect(ScrollbackSearch.nextMatchingLine(lines, query: "bites", from: 99, up: true) == 3)
        #expect(ScrollbackSearch.nextMatchingLine(lines, query: "bites", from: -5, up: false) == 1)
        #expect(ScrollbackSearch.nextMatchingLine(lines, query: "", from: lines.count, up: true) == nil)
        #expect(ScrollbackSearch.nextMatchingLine([], query: "rat", from: 0, up: true) == nil)
        #expect(ScrollbackSearch.nextMatchingLine(lines, query: "RAT", from: lines.count, up: false) == nil, "nothing below the bottom")
    }

    @Test func matchesAreInUTF16UnitsAndCaseGoesByEachUnitAsKotlinsDoes() {
        // The emoji is two units, and é one
        #expect(ScrollbackSearch.matchStarts("🐀 café CAFÉ", query: "café") == [3, 8])
        // ß has no one-character capital, so it is not s, though its full one starts with S; Σ's two small forms are
        // each Σ; ᾳ is ᾼ, but not Α, its full capital's first character
        #expect(ScrollbackSearch.matchStarts("Straße", query: "STRASE") == [])
        #expect(ScrollbackSearch.matchStarts("ὈΔΥΣΣΕΎΣ", query: "ὀδυσσεύς") == [0])
        #expect(ScrollbackSearch.matchStarts("ᾳ ᾼ", query: "ᾼ") == [0, 2])
        #expect(ScrollbackSearch.matchStarts("ᾳ", query: "α") == [])
    }
}
