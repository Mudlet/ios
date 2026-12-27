import Foundation
import Testing

@testable import Mudlet

/// A package's Markdown, as the blocks its page shows and the words its row does
@Suite struct PackageDescriptionTests {
    private func shown(_ markdown: String) -> [String] {
        MarkdownBlock.blocks(of: markdown).map { block in
            let kind =
                switch block.kind {
                case .text: ""
                case .code: "code "
                case .rule: "rule"
                case .heading(let level): "h\(level) "
                }
            let text = block.kind == .rule ? "" : String(block.text.characters)
            return kind + String(repeating: ">", count: block.depth) + (block.marker.map { "\($0) " } ?? "")
                + (block.quoted ? "| " : "") + text
        }
    }

    @Test func headingsParagraphsAndCodeAreBlocksOfTheirOwn() {
        let markdown =
            "# Echo Package\n\nEchoes **loudly**\nand well.\n\n### Use\n\n"
            + "```lua\nif x then\n  y()\nend\n```\n\n---\nEnd"
        #expect(
            shown(markdown) == [
                "h1 Echo Package", "Echoes loudly and well.", "h3 Use", "code if x then\n  y()\nend", "rule", "End",
            ])
    }

    @Test func eachItemOfAListHasItsMarkerOnce() {
        let markdown = "- one\n\n  more of it\n  1. first\n  2. second\n\n  last of it\n- two\n"
        #expect(
            shown(markdown) == [">• one", ">more of it", ">>1. first", ">>2. second", ">last of it", ">• two"])
    }

    @Test func anItemKeepsItsNumberWhateverItStartsWith() {
        #expect(shown("1. > Type map\n2. > Type help") == [">1. | Type map", ">2. | Type help"])
        #expect(shown("One.\n\n> Two.\n\nThree.") == ["One.", "| Two.", "Three."])
        #expect(shown("1. ```\n   map\n   ```\n2. # Help") == ["code >1. map", "h1 >2. Help"])
        #expect(
            shown("1. - north\n   - south\n\n   Then rest\n2. Done")
                == [">>1. • north", ">>• south", ">Then rest", ">2. Done"])
    }

    @Test func whatIsHtmlIsStillThere() {
        let markdown = "# My UI\n\n<p>Type ui start first.</p>\n\nThanks!"
        let blocks = shown(markdown)
        #expect(blocks.first == "h1 My UI")
        #expect(blocks.contains { $0.contains("Type ui start first.") }, "\(blocks)")
        #expect(blocks.last == "Thanks!")
        #expect(shown("Type go <direction>") == ["Type go <direction>"])
    }

    @Test func aTablesRowIsALine() {
        let markdown = "| Key | Does |\n| --- | --- |\n| F1 | Help |\n| F2 | Map |"
        #expect(shown(markdown) == ["Key · Does", "F1 · Help", "F2 · Map"])
        let gaps = "| Key | Shift | Does |\n| --- | --- | --- |\n| F1 | | Help |\n| | F2 | Map |"
        #expect(shown(gaps) == ["Key · Shift · Does", "F1 · – · Help", "– · F2 · Map"])
    }

    @Test func aLinkKeepsWhereItGoes() throws {
        let block = try #require(MarkdownBlock.blocks(of: "See [the site](https://www.mudlet.org).").first)
        #expect(String(block.text.characters) == "See the site.")
        #expect(block.text.runs.compactMap(\.link) == [URL(string: "https://www.mudlet.org")])
    }

    @Test func aRowHasTheWordsWithoutTheTitle() {
        #expect(
            MarkdownBlock.summary(of: "# Echo\n\nShows text.\n\n## `cecho`\n\nIn colour.\n\n---")
                == "Shows text.\ncecho\nIn colour.")
        #expect(MarkdownBlock.summary(of: "# Echo Package\n\nEchoes.\n\n- loud") == "Echoes.\n• loud")
        #expect(MarkdownBlock.summary(of: "# Echo Package") == "Echo Package")
        #expect(MarkdownBlock.summary(of: "Reads the game aloud") == "Reads the game aloud")
    }
}
