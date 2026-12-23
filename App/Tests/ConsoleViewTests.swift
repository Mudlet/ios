import Foundation
import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing

@testable import Mudlet

struct ConsoleLinkLayerTests {
    private let exits = FakeText("Exits: ").plus("north", fg: 10, link: 1).plus(", ").plus("south", fg: 10, link: 2)

    private func links(_ text: AttributedString) -> [(String, URL?)] {
        text.runs.map { (String(text[$0.range].characters), $0.link) }
    }

    private func foreground(_ run: AttributedString.Runs.Run) -> Color? {
        run.attributes[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self]
    }

    @Test func aLinksURLNamesItAndNoOtherURLDoes() throws {
        #expect(ConsoleRendering.linkID(try #require(ConsoleRendering.linkURL(7))) == 7)
        #expect(ConsoleRendering.linkID(try #require(URL(string: "https://mudlet.org/7"))) == nil)
    }

    @Test func theLayerLinksOnlyTheLinksItIsGivenAndShowsNothing() throws {
        let spans = ConsoleLinks.linkSpans(exits.runs, length: exits.text.utf16.count)
        let layer = ConsoleRendering.linkLayer(
            exits.text, runs: exits.runs, colors: ConsoleColors(), links: spans.filter { $0.link == 2 })
        #expect(String(layer.characters) == exits.text)
        let linked = links(layer).filter { $0.1 != nil }
        #expect(linked.map(\.0) == ["south"])
        #expect(linked.map(\.1) == [ConsoleRendering.linkURL(2)])
        for run in layer.runs {
            #expect(foreground(run) == Color.clear)
            #expect(run.attributes[AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] == nil)
        }
    }

    @Test func aLinkInsideAColourRunIsCutOutOfIt() throws {
        // One run of colour holds the text and the link; the link alone is linked
        let line = FakeText("go ", fg: 2).plus("east", fg: 2, link: 3).plus(" now", fg: 2)
        let spans = ConsoleLinks.linkSpans(line.runs, length: line.text.utf16.count)
        let layer = ConsoleRendering.linkLayer(line.text, runs: line.runs, colors: ConsoleColors(), links: spans)
        #expect(links(layer).filter { $0.1 != nil }.map(\.0) == ["east"])
    }

    @Test func theTimeComesFirstInDesktopsColour() throws {
        let stamp = timeStamp(0, zone: try #require(TimeZone(identifier: "UTC")))
        let drawn = ConsoleRendering.attributed("hi", runs: [], colors: ConsoleColors(), stamp: stamp)
        #expect(String(drawn.characters) == "00:00:00.000 hi")
        let first = try #require(drawn.runs.first)
        #expect(String(drawn[first.range].characters) == stamp)
        #expect(foreground(first) == ConsoleRendering.timeStampColor)

        let layer = ConsoleRendering.linkLayer("hi", runs: [], colors: ConsoleColors(), stamp: stamp, links: [])
        #expect(String(layer.characters) == "00:00:00.000 hi")
        #expect(layer.runs.first.flatMap(foreground) == Color.clear)
    }

    @Test func increasedContrastRaisesOnlyWhatReadsTooFaintly() throws {
        // Mudlet's blue, 0x2060EE, reads at 4:1 on black; the console's grey, at 9:1, is kept
        let line = FakeText("dim", fg: 4).plus(" grey")
        let plain = ConsoleRendering.attributed(line.text, runs: line.runs, colors: ConsoleColors())
        let raised = ConsoleRendering.attributed(
            line.text, runs: line.runs, colors: ConsoleColors(), increasedContrast: true)
        let plainRuns = Array(plain.runs)
        let raisedRuns = Array(raised.runs)
        #expect(foreground(plainRuns[0]) != foreground(raisedRuns[0]))
        #expect(foreground(plainRuns[1]) == foreground(raisedRuns[1]))
    }
}

@MainActor
struct ConsoleLineViewTests {
    private let text = "Exits: north, south"
    private let north = LinkSpan(link: 1, start: 7, end: 12)
    private let south = LinkSpan(link: 2, start: 14, end: 19)

    @Test func aSpanIsCutByUtf16Units() {
        #expect(ConsoleLineView.text(of: north, in: text) == "north")
        #expect(ConsoleLineView.text(of: LinkSpan(link: 1, start: 1, end: 3), in: "a👍b") == "👍")
        #expect(ConsoleLineView.text(of: LinkSpan(link: 1, start: 5, end: 9), in: "abc") == "")
    }

    @Test func voiceOverFollowsEachLinkAndPicksFromItsMenu() {
        let answers = [
            1: ConsoleLink(tooltip: "Go north", visited: true),
            2: ConsoleLink(
                menu: true,
                items: [
                    ConsoleLink.Item(label: "Go south"), ConsoleLink.Item(separator: true),
                    ConsoleLink.Item(label: "Locked", enabled: false), ConsoleLink.Item(),
                ]),
        ]
        let actions = ConsoleLineView.actions([north, south], answers: answers, text: text)
        #expect(
            actions.map(\.label) == [
                "Follow link: Go north, visited", "Follow link: south", "south: Go south", "south: south",
            ])
        #expect(actions.map(\.item) == [nil, nil, 0, 3])
        #expect(actions.map(\.link) == [1, 2, 2, 2])
        #expect(Set(actions.map(\.id)).count == actions.count)
    }

    @Test func aDisabledLinkIsNotFollowedAndAnUnansweredOneIs() {
        let actions = ConsoleLineView.actions(
            [north, south], answers: [1: ConsoleLink(disabled: true)], text: text)
        #expect(actions.map(\.label) == ["Follow link: south"])
    }

    @Test func aLinkIsNotNamedByWordsTheGameConceals() {
        let blanked = "Exits:      , south"
        #expect(
            ConsoleLineView.actions([north, south], answers: [:], text: blanked).map(\.label)
                == ["Follow link: hidden link", "Follow link: south"])
        let tip = [1: ConsoleLink(tooltip: "Go north")]
        #expect(
            ConsoleLineView.actions([north], answers: tip, text: blanked).map(\.label) == ["Follow link: Go north"])
    }

    @Test func aScriptsConsoleConcealsWhatTheGameDoes() {
        let row = WindowText.Row(
            text: "a north b",
            runs: [
                ColorRun(start: 0, length: 2), ColorRun(start: 2, length: 5, link: 4), ColorRun(start: 7, length: 2),
            ])
        #expect(ConsoleRowView.concealing([], in: row) == row)
        let hidden = ConsoleRowView.concealing([4], in: row)
        #expect(hidden.runs[1].link == 0)
        #expect(ConsoleLinks.concealed(hidden.text, runs: hidden.runs) == "a       b")
        let drawn = ConsoleWindowView.attributed(hidden)
        #expect(String(drawn.characters) == "a       b")
        #expect(drawn.runs.allSatisfy { $0.link == nil })
        // One the engine does not conceal, over concealed words, is still followed
        var open = row
        open.runs[1].attributes = .concealed
        let followed = ConsoleWindowView.attributed(open)
        #expect(String(followed.characters) == "a       b")
        #expect(followed.runs.contains { $0.link != nil })
    }

    @Test func aDisabledLinksMenuOffersNoItems() {
        let menu = ConsoleLink(menu: true, items: [ConsoleLink.Item(label: "Go north")], disabled: true)
        #expect(ConsoleLineView.actions([north], answers: [1: menu], text: text).isEmpty)
    }

    @Test func eachMenuIsOfferedOnceUnderItsTitle() {
        let item = ConsoleLink.Item(label: "Look")
        let answers = [
            1: ConsoleLink(menu: true, menuTitle: "Ways", items: [item]),
            2: ConsoleLink(tooltip: "Go south", menu: true, items: [item]),
        ]
        let menus = ConsoleLineView.menus([north, south, north], answers: answers, text: text)
        #expect(menus.map(\.title) == ["Ways", "Go south"])
        #expect(menus.map(\.link) == [1, 2])
        let disabled = [1: ConsoleLink(menu: true, items: [item], disabled: true)]
        #expect(ConsoleLineView.menus([north], answers: disabled, text: text).isEmpty)
    }

    @Test func thePointerShowsEachToolTipOnce() {
        let answers = [1: ConsoleLink(tooltip: " Go north "), 2: ConsoleLink(tooltip: "")]
        #expect(ConsoleLineView.hint([north, south, north], answers: answers) == "Go north")
    }
}

@MainActor
struct ConsoleMetricsTests {
    @Test func theCellsThatFitAreCountedWithinTheSidePadding() {
        let cell = CGSize(width: 10, height: 20)
        let screen = ConsoleMetrics.fit(CGSize(width: 816, height: 410), sidePadding: 16, cell: cell)
        #expect(screen == StartSizes.Screen(columns: 80, rows: 20))
        #expect(ConsoleMetrics.fit(.zero, sidePadding: 16, cell: cell) == nil)
        #expect(
            ConsoleMetrics.fit(CGSize(width: 8, height: 5), sidePadding: 16, cell: cell)
                == StartSizes.Screen(columns: 1, rows: 1))
    }

    @Test func aWiderFontFitsFewerCells() {
        let small = ConsoleMetrics.cell(points: 12)
        let large = ConsoleMetrics.cell(points: 24)
        #expect(small.width > 0 && small.height > 0)
        #expect(large.width > small.width * 1.9)
        #expect(large.height > small.height)
    }

    @Test func aPinchScalesTheSizeItStartedFrom() {
        #expect(ConsoleMetrics.pinched(from: 14, magnification: 1.5) == 21)
        #expect(ConsoleMetrics.pinched(from: 14, magnification: 0.5) == 7)
    }
}
