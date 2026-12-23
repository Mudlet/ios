import Testing
@testable import MudletCore

/// The game's links in a line of the main console
struct ConsoleLinksTests {
    private func run(_ start: Int, _ length: Int, fg: Int = -1, bg: Int = -1, _ attributes: TextAttributes = [], link: Int = 0) -> ColorRun {
        ColorRun(start: start, length: length, fg: fg, bg: bg, attributes: attributes, link: link)
    }

    @Test func eachLinkIsASpanOfItsCharacters() {
        // "go: north or south", the two directions links 3 and 4
        let line = [run(0, 4), run(4, 5, [.underline], link: 3), run(9, 4), run(13, 5, [.underline], link: 4)]
        #expect(ConsoleLinks.linkSpans(line, length: 18) == [LinkSpan(link: 3, start: 4, end: 9), LinkSpan(link: 4, start: 13, end: 18)])
    }

    @Test func runsOfOneLinkNextToEachOtherAreOneSpanButApartAreTwo() {
        // A link whose colour changes half way, then the same id again after a gap
        let line = [run(0, 2, fg: 1, link: 7), run(2, 3, fg: 2, link: 7), run(5, 1), run(6, 2, fg: 1, link: 7)]
        #expect(ConsoleLinks.linkSpans(line, length: 8) == [LinkSpan(link: 7, start: 0, end: 5), LinkSpan(link: 7, start: 6, end: 8)])
    }

    @Test func runsWithoutALinkOrOutsideTheLineMakeNoSpan() {
        // Link 0 is none; an empty run, and one starting past the end, make no span
        #expect(ConsoleLinks.linkSpans([run(0, 3, fg: 1, bg: 0, [.strikeOut])], length: 3) == [])
        let line = [run(0, 0, link: 2), run(2, 10, link: 5), run(20, 2, link: 6)]
        #expect(ConsoleLinks.linkSpans(line, length: 4) == [LinkSpan(link: 5, start: 2, end: 4)])
    }

    @Test func aLinkIsCalledByItsToolTipElseByItsText() {
        let withTip = ConsoleLink(tooltip: " the stew ", menu: true)
        #expect(ConsoleLinks.linkLabel(withTip, text: "stew") == "the stew")
        var blank = withTip
        blank.tooltip = "  "
        #expect(ConsoleLinks.linkLabel(blank, text: " stew ") == "stew")
        #expect(ConsoleLinks.linkLabel(nil, text: "stew") == "stew")
        // Trimmed as Kotlin trims: a no-break space too
        #expect(ConsoleLinks.linkLabel(nil, text: "\u{00A0}stew\u{2007}") == "stew")
    }

    private func answer(fg: Int? = nil, bg: Int? = nil, styles: TextAttributes? = nil, concealed: Bool = false) -> ConsoleLink {
        ConsoleLink(concealed: concealed, fg: fg, bg: bg, styles: styles)
    }

    @Test func aLinkIsPaintedAsItsAnswerSaysOverItsRunsOwn() {
        // "go: north", north link 7 in red, underlined and blinking; visited, it is purple, italic and not underlined
        let line = [run(0, 4, [.bold]), run(4, 5, fg: 1, [.underline, .blink], link: 7)]
        let visited = answer(fg: ColorRun.rgb(0x800080), styles: [.italic])
        let painted = ConsoleLinks.linkRuns(line) { [7: visited][$0] }
        // Blink is the run's, not the link's; the text outside the link, and the run's background, are untouched
        #expect(painted == [run(0, 4, [.bold]), run(4, 5, fg: ColorRun.rgb(0x800080), [.italic, .blink], link: 7)])
        #expect(line[1] == run(4, 5, fg: 1, [.underline, .blink], link: 7), "the line itself is kept")
        let dark = answer(bg: ColorRun.rgb(0x202020))
        #expect(ConsoleLinks.linkRuns(line) { [7: dark][$0] }[1].bg == ColorRun.rgb(0x202020))
    }

    @Test func aLinkWithNoAnswerOrNothingNewKeepsTheSameRuns() {
        let line = [run(0, 4), run(4, 5, fg: 1, [.underline], link: 7)]
        #expect(ConsoleLinks.linkRuns(line) { _ in nil } == line)
        #expect(ConsoleLinks.linkRuns(line) { [7: answer()][$0] } == line)
        #expect(ConsoleLinks.linkRuns(line) { [7: answer(fg: 1, styles: [.underline])][$0] } == line)
    }

    @Test func aConcealedLinkIsDrawnAndReadAsBlanks() {
        let line = [run(0, 4), run(4, 5, fg: 1, [.underline], link: 7), run(9, 4), run(13, 5, link: 8)]
        let answers = [7: answer(concealed: true), 8: answer()]
        let painted = ConsoleLinks.linkRuns(line) { answers[$0] }
        #expect(painted[1].attributes == [.underline, .concealed])
        #expect(painted[3].attributes == [])
        let spans = ConsoleLinks.linkSpans(line, length: 18)
        #expect(ConsoleLinks.concealLinks("go: north or south", spans: spans) { answers[$0] } == "go:       or south")
        #expect(ConsoleLinks.concealLinks("go: north or south", spans: spans) { _ in nil } == "go: north or south")
    }

    @Test func textDrawnConcealedIsReadAsBlanksWhateverConcealsIt() {
        let line = [run(0, 4), run(4, 5, fg: 1, [.concealed]), run(9, 4), run(13, 5, link: 8)]
        #expect(ConsoleLinks.concealed("go: north or south", runs: line) == "go:       or south")
        let painted = ConsoleLinks.linkRuns(line) { [8: answer(concealed: true)][$0] }
        #expect(ConsoleLinks.concealed("go: north or south", runs: painted) == "go:       or      ")
        #expect(ConsoleLinks.concealed("go", runs: [run(1, 9, [.concealed]), run(5, 2, [.concealed])]) == "g ")
    }

    @Test func spansAndBlanksCountUTF16Units() {
        // "🐀: north", the emoji before the link two units
        let line = [run(0, 4), run(4, 5, link: 9)]
        let spans = ConsoleLinks.linkSpans(line, length: 9)
        #expect(spans == [LinkSpan(link: 9, start: 4, end: 9)])
        #expect(ConsoleLinks.concealLinks("🐀: north", spans: spans) { _ in ConsoleLink(concealed: true) } == "🐀:      ")
    }
}
