import Testing
@testable import MudletCore

struct SpeechEchoesTests {
    @Test func wordsSetCasePunctuationAndSpacingAside() {
        #expect(SpeechEchoes.words("  A rat\tbites   YOU! ") == "a rat bites you")
        #expect(SpeechEchoes.words("HP:100  SP:42") == "hp 100 sp 42")
        #expect(SpeechEchoes.words("... !!! --") == "")
        #expect(SpeechEchoes.words("مرحبا،  بك.") == "مرحبا بك")
        #expect(SpeechEchoes.words("ÜNÏCÖDÉ 𝟙") == "ünïcödé 𝟙")
    }

    @Test func aLineAfterTheSameSpeechIsAnEchoOnceWithinTheWindow() {
        var echoes = SpeechEchoes(windowMs: 1_000)
        echoes.speechSaid("A rat bites you.", nowMs: 10_000)
        #expect(echoes.lineEchoesSpeech("A rat flees.", nowMs: 10_100) == false, "other words")
        #expect(echoes.lineEchoesSpeech("a rat bites you", nowMs: 10_500) == true)
        #expect(echoes.lineEchoesSpeech("A rat bites you.", nowMs: 10_600) == false, "the speech answered one line")

        echoes.speechSaid("A rat bites you.", nowMs: 20_000)
        #expect(echoes.lineEchoesSpeech("A rat bites you.", nowMs: 21_001) == false, "too late")
    }

    @Test func speechAfterTheSameLineIsAnEchoOnceWithinTheWindow() {
        var echoes = SpeechEchoes(windowMs: 1_000)
        echoes.lineRead("You are hungry.", nowMs: 5_000)
        #expect(echoes.speechEchoesLine("you are HUNGRY", nowMs: 6_000) == true)
        #expect(echoes.speechEchoesLine("You are hungry.", nowMs: 6_000) == false, "the line answered one speech")
    }

    @Test func linesAndSpeechAreKeptApart() {
        var echoes = SpeechEchoes()
        echoes.lineRead("The guard waves you through.", nowMs: 0)
        #expect(
            echoes.lineEchoesSpeech("The guard waves you through.", nowMs: 10) == false,
            "a line does not echo a line: the game may send one twice"
        )
        echoes.speechSaid("Low health!", nowMs: 0)
        #expect(echoes.speechEchoesLine("Low health!", nowMs: 10) == false, "speech does not echo speech: a script may say it twice")
    }

    @Test func textWithNoWordsIsNeverAnEcho() {
        var echoes = SpeechEchoes()
        echoes.speechSaid("...", nowMs: 0)
        #expect(echoes.lineEchoesSpeech("!!!", nowMs: 1) == false)
        #expect(SpeechEchoes.indexOfSame(["---", "..."], "!!!") == -1)
    }

    @Test func indexOfSameFindsTheFirstLineWithTheSameWords() {
        let lines = ["You see a lantern.", "A rat bites you.", "a rat bites you"]
        #expect(SpeechEchoes.indexOfSame(lines, "A RAT bites you!") == 1)
        #expect(SpeechEchoes.indexOfSame(lines, "A rat flees.") == -1)
    }

    @Test func aFloodKeepsTheLatest() {
        var echoes = SpeechEchoes()
        for i in 1...40 { echoes.speechSaid("line \(i)", nowMs: 0) }
        #expect(echoes.lineEchoesSpeech("line 1", nowMs: 0) == false, "the oldest went")
        #expect(echoes.lineEchoesSpeech("line 40", nowMs: 0) == true)
    }
}
