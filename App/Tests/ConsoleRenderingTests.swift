import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing

@testable import Mudlet

struct ConsoleRenderingTests {
    private func parts(_ text: String, _ runs: [ColorRun]) -> [(String, ConsoleColor?)] {
        let spans = ConsoleText.spans(runs, length: text.utf16.count)
        return ConsoleRendering.segments(text, spans: spans).map { (String(text[$0.range]), $0.span?.foreground) }
    }

    private func parts(_ line: FakeText) -> [(String, ConsoleColor?)] {
        parts(line.text, line.runs)
    }

    private func foregrounds(_ text: AttributedString) -> [(String, Color.Resolved?)] {
        text.runs.map { run in
            let color = run.attributes[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self]
            return (String(text[run.range].characters), color?.resolve(in: EnvironmentValues()))
        }
    }

    private func isClose(_ resolved: Color.Resolved?, to color: ConsoleColor) -> Bool {
        guard let resolved else { return false }
        let expected = [Float(color.red), Float(color.green), Float(color.blue)].map { $0 / 255 }
        return zip([resolved.red, resolved.green, resolved.blue], expected).allSatisfy { abs($0 - $1) < 0.002 }
    }

    @Test func eachRunIsDrawnInItsColour() throws {
        let line = FakeText("Hello ", fg: 1).plus("world", fg: 2)
        let drawn = parts(line)
        #expect(drawn.map(\.0) == ["Hello ", "world"])
        #expect(drawn.map(\.1) == [ConsoleText.ansiColor(1), ConsoleText.ansiColor(2)])

        let attributed = ConsoleRendering.attributed(line.text, runs: line.runs, colors: ConsoleColors())
        #expect(String(attributed.characters) == "Hello world")
        let runs = foregrounds(attributed)
        try #require(runs.map(\.0) == ["Hello ", "world"])
        #expect(isClose(runs[0].1, to: ConsoleText.ansiColor(1)))
        #expect(isClose(runs[1].1, to: ConsoleText.ansiColor(2)))
    }

    @Test func textOutsideTheRunsIsTheConsolesForeground() throws {
        let colors = ConsoleColors.of("#112233 #445566")
        let line = FakeText("plain ").plus("red", fg: 1)
        let attributed = ConsoleRendering.attributed(line.text, runs: line.runs, colors: colors)
        let runs = foregrounds(attributed)
        try #require(runs.map(\.0) == ["plain ", "red"])
        #expect(isClose(runs[0].1, to: colors.foreground))
        #expect(isClose(runs[1].1, to: ConsoleText.ansiColor(1)))
    }

    @Test func aRunEndingInsideACharacterTakesItWhole() {
        // The thumb and its skin tone are one character of four UTF-16 code units; the first run ends between them
        let emoji = parts("a👍🏽b", [ColorRun(start: 0, length: 3, fg: 1), ColorRun(start: 3, length: 3, fg: 2)])
        #expect(emoji.map(\.0) == ["a👍🏽", "b"])
        #expect(emoji.map(\.1) == [ConsoleText.ansiColor(1), ConsoleText.ansiColor(2)])

        // Inside a surrogate pair
        let pair = parts("👍x", [ColorRun(start: 0, length: 1, fg: 1), ColorRun(start: 1, length: 2, fg: 2)])
        #expect(pair.map(\.0) == ["👍", "x"])

        // e and its combining acute accent are one character
        let accent = FakeText("e", fg: 1).plus("\u{301}x", fg: 2)
        #expect(parts(accent).map(\.0) == ["e\u{301}", "x"])
        #expect(parts(accent).map(\.1) == [ConsoleText.ansiColor(1), ConsoleText.ansiColor(2)])
        let attributed = ConsoleRendering.attributed(accent.text, runs: accent.runs, colors: ConsoleColors())
        #expect(String(attributed.characters) == accent.text)
    }

    @Test func anEmptyLineOrRunsPastItsEndDrawNothingAmiss() {
        let past = [ColorRun(start: 0, length: 4, fg: 1)]
        let empty = ConsoleRendering.attributed("", runs: past, colors: ConsoleColors())
        #expect(empty.characters.isEmpty)
        let line = parts("ab", [ColorRun(start: 1, length: 9, fg: 1)])
        #expect(line.map(\.0) == ["a", "b"])
        #expect(line.map(\.1) == [nil, ConsoleText.ansiColor(1)])
    }

    @Test func theSearchsMatchesAreBlackOnYellowAlsoWithIncreasedContrast() throws {
        let line = FakeText("The rat ", fg: 1).plus("bites", fg: 2)
        for increased in [false, true] {
            let drawn = ConsoleRendering.attributed(
                line.text, runs: line.runs, colors: ConsoleColors(), stamp: "12:00:00.000 ",
                matched: ScrollbackSearch.matchedRanges(line.text, query: "RAT B"), increasedContrast: increased)
            let marked = drawn.runs.filter {
                let background = $0.attributes[AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self]
                return isClose(background?.resolve(in: EnvironmentValues()), to: ConsoleColor(rgb: 0xFFFF00))
            }
            #expect(marked.map { String(drawn[$0.range].characters) }.joined() == "rat b")
            for run in marked {
                let color = run.attributes[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self]
                #expect(isClose(color?.resolve(in: EnvironmentValues()), to: ConsoleColor(rgb: 0x000000)))
            }
        }
    }
}
