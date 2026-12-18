import Testing
@testable import MudletSuggest

struct FuzzyMatchTests {
    private func score(_ query: String, _ candidate: String) throws -> Double {
        try #require(FuzzyMatch.score(query, candidate), "'\(query)' should match '\(candidate)'")
    }

    @Test func subsequenceMatchesAndOthersDoNot() throws {
        _ = try score("gc", "get coins from corpse")
        _ = try score("GCFC", "get coins from corpse")
        #expect(FuzzyMatch.score("cg", "get coins") == nil)
        #expect(FuzzyMatch.score("x", "get coins") == nil)
        #expect(FuzzyMatch.score("get coins!", "get coins") == nil)
        #expect(FuzzyMatch.score("", "anything") == 0)
    }

    @Test func wordStartsBeatScatteredCharacters() throws {
        #expect(try score("gc", "get coins") > score("gc", "magic"))
        #expect(try score("gc", "get coins") > score("gc", "eggcup"))
        #expect(try score("ks", "kill snake") > score("ks", "kicks"))
    }

    @Test func aPrefixBeatsEverythingElse() throws {
        let prefix = try score("ge", "get everything")
        #expect(prefix >= FuzzyMatch.prefixBonus)
        #expect(try prefix > score("ge", "gaze east"))
        #expect(try prefix > score("ge", "say get"))
        #expect(try score("Ki", "kill rat") >= FuzzyMatch.prefixBonus)
    }

    @Test func consecutiveCharactersBeatGaps() throws {
        #expect(try score("cor", "get corpse") > score("cor", "get cxoxrpse"))
    }

    @Test func theBestAlignmentIsFoundNotTheFirstGreedyOne() throws {
        // Greedy takes the "c" of "scan" (5 points in all); the best alignment takes the word start "coins":
        // g at the start 11, a gap of 8 then c at a word start 7 - 8, o right after it 1 + 4
        #expect(abs(try score("gco", "get scan coins") - 15) < 1e-9)
    }
}

// Java's Character.toUpperCase('ß') is ß, as its full mapping SS is two units: ß is not s in any case
@Test func anEszettIsNoS() {
    #expect(!TextUnits.sameIgnoringCase(0xDF, 0x73))
    #expect(FuzzyMatch.score("s", "ß") == nil)
    #expect(TextUnits.lowercase(0x130) == 0x69)
}
