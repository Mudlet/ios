import Testing
@testable import MudletSuggest

final class SuggestCodecTests {
    let clock = TestClock(5_000_000)

    private func suggester(_ config: CommandSuggester.Config = CommandSuggester.Config()) -> CommandSuggester {
        let clock = clock
        return CommandSuggester(config: config) { clock.now }
    }

    private func snapshot(_ s: CommandSuggester, _ inputs: [String]) -> [[Suggestion]] {
        inputs.map { s.suggest($0).items }
    }

    @Test func aRoundTripKeepsHistoryRankingAndPredictions() {
        let s = suggester()
        for command in ["kill rat", "loot", "say tab\there", "say a\\b", "kill rat", "loot", "open door"] {
            s.recordSent(command)
            clock.now += 1000
        }
        s.observeLine("The door is closed.")
        s.recordSent("open door")
        s.recordSent("kill rat")
        let text = s.save()
        #expect(text.hasPrefix(SuggestCodec.header + "\n"))

        let copy = suggester()
        _ = copy.load(text)
        #expect(copy.save() == text)
        let inputs = ["", "k", "lo", "say", "od"]
        #expect(snapshot(s, inputs) == snapshot(copy, inputs))
        #expect(copy.suggest("say").items.map(\.text).contains("say tab\there"))
        #expect(copy.suggest("say").items.map(\.text).contains("say a\\b"))
    }

    @Test func androidsFileLoads() {
        // As Android's SuggestCodec writes it: its doubles end in ".0", its history is in its HashMap's order
        let text = "mudlet-suggest 1\nh\t1\t1.0\t5000000\tloot\nh\t2\t1.9990000000000001\t5001000\tkill rat\np\tkill rat\ns\tc:kill rat\tloot\t1.0\ns\tw:kill\tloot\t1.0\n"
        let s = suggester()
        #expect(s.load(text) == CommandSuggester.LoadResult(recognised: true, skippedLines: 0))
        #expect(s.suggest("").items.first?.text == "loot")
        #expect(s.suggest("").items.first?.source == .sequence)
    }

    @Test func loadingReplacesTheState() {
        let s = suggester()
        s.recordSent("north")
        let other = suggester()
        other.recordSent("south")
        _ = s.load(other.save())
        #expect(s.suggest("").items.map(\.text) == ["south"])
    }

    @Test func damagedLinesAreSkippedAndTheRestKept() {
        let text = [
            SuggestCodec.header,
            "h\t2\t1.5\t5000000\tlook",
            "h\tx\t1.5\t5000000\tbad count",
            "h\t1\tNaN\t5000000\tbad weight",
            "h\t1\t-1\t5000000\tnegative weight",
            "h\t1\t1.0\t5000000",
            "h\t1\t1.0\t5000000\tbad\\qescape",
            "h\t1\t1.0\t5000000\tdangling\\",
            "h\t1\t1.0\t5000000\t   ",
            "s\tc:look\tnorth\tInfinity",
            "s\tc:look\t\t1.0",
            "z\twhat\tis\tthis",
            "",
            "garbage",
            "h\t1\t1.0\t5000000\tnorth",
            "s\tc:look\tnorth\t2.0",
            "p\t",
            "p\tlook\textra",
        ].joined(separator: "\n")
        let s = suggester()
        #expect(s.load(text) == CommandSuggester.LoadResult(recognised: true, skippedLines: 14))
        #expect(s.historySize == 2)
        s.recordSent("look")
        #expect(s.suggest("").items.first?.text == "north")
        #expect(s.suggest("").items.first?.source == .sequence)
    }

    @Test(arguments: ["", "mudlet-suggest 2\nh\t1\t1.0\t0\tlook", "h\t1\t1.0\t0\tlook", "\u{0}\u{1}binary"])
    func anotherFormatOrVersionLoadsNothing(_ text: String) {
        let s = suggester()
        s.recordSent("old")
        #expect(s.load(text) == CommandSuggester.LoadResult(recognised: false, skippedLines: 0))
        #expect(s.historySize == 0)
    }

    @Test func theCapsApplyWhileLoading() {
        let big = suggester()
        for n in 0..<50 {
            big.recordSent("say \(n)")
            clock.now += 1000
        }
        let small = suggester(CommandSuggester.Config(maxHistory: 10))
        _ = small.load(big.save())
        #expect(small.historySize == 10)
        // the most recent are kept
        #expect(Set(small.suggest("", limit: 20).items.map(\.text)) == Set((40...49).map { "say \($0)" }))
    }

    @Test func parseRefusesWhatWriteNeverWrites() {
        #expect(SuggestCodec.parse("h\t1\t1.0\t0\ta\tb") == nil)
        #expect(SuggestCodec.parse("l\tkey\tnext") == nil)
        #expect(SuggestCodec.parse("l\ta\\tb\tc\\nd\t1.0") == .line(key: "a\tb", next: "c\nd", count: 1))
    }

    @Test func linesEndAsJavasReaderEndsThem() {
        #expect(SuggestCodec.readLines("a\nb\r\nc\rd") == ["a", "b", "c", "d"])
        #expect(SuggestCodec.readLines("a\n\nb\n") == ["a", "", "b"])
        #expect(SuggestCodec.readLines("a\u{2028}b\u{85}c") == ["a\u{2028}b\u{85}c"])
        #expect(SuggestCodec.readLines("") == [])
    }
}
