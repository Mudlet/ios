import Testing
@testable import MudletCore

struct ConsoleCellsTests {
    private func end(_ text: String, _ columns: Int) -> Int { ConsoleCells.end(text, columns: columns) }

    @Test func aRowOfLettersTakesACellALetter() {
        #expect(end("abcdef", 3) == 3)
        #expect(end("abcdef", 40) == 6)
        #expect(end("abcdef", 0) == 0)
        #expect(end("", 3) == 0)
    }

    @Test func aWideCharacterTakesTwoCellsAndIsLeftOutWhereOnlyOneIsLeft() {
        // Four CJK characters, eight cells
        let cjk = "\u{4E2D}\u{6587}\u{5B57}\u{7B26}"
        #expect(end(cjk, 4) == 2)
        #expect(end(cjk, 5) == 2)
        #expect(end("a" + cjk, 2) == 1)
        // Hangul syllables, kana and fullwidth forms too
        #expect(end("\u{D55C}\u{AE00}", 3) == 1)
        #expect(end("\u{30AB}\u{30CA}\u{FF21}", 5) == 2)
        // A Hangul syllable written as its initial, medial and final jamo: one grapheme, two cells; a lone medial, none
        #expect(end("\u{1100}\u{1161}\u{11A8}a", 2) == 3)
        #expect(end("\u{1161}a", 1) == 2)
        // The place-of-interest sign, which the desktop widens itself
        #expect(end("\u{2318}", 1) == 0)
    }

    @Test func aCharacterOutsideTheBmpIsNeverSplit() {
        // U+20000, a CJK ideograph outside the BMP (two cells), then a letter
        let row = "\u{20000}a"
        #expect(end(row, 1) == 0)
        #expect(end(row, 2) == 2)
        #expect(end(row, 3) == 3)
        // U+1D400, a mathematical letter outside the BMP: one cell, two UTF-16 units
        #expect(end("\u{1D400}\u{1D400}b", 2) == 4)
    }

    @Test func combiningMarksAndFormatCharactersTakeNoCellAndStayWithTheirLetter() {
        // e and a combining acute, twice: two cells, both marks kept
        #expect(end("e\u{0301}e\u{0301}x", 2) == 4)
        // Thai: a consonant and a vowel above it, then another consonant
        #expect(end("\u{0E01}\u{0E34}\u{0E02}", 1) == 2)
        // Thai SARA AM, a letter of its own but spacing as a mark of the consonant before it: one cell, never split
        #expect(end("\u{0E01}\u{0E33}x", 1) == 2)
        #expect(end("\u{0E01}\u{0E33}x", 0) == 0)
        // Halfwidth katakana with the voiced and semi-voiced marks: one cell each
        #expect(end("\u{FF76}\u{FF9E}\u{FF8A}\u{FF9F}x", 2) == 4)
        // A soft hyphen and a zero-width space take none
        #expect(end("a\u{00AD}b\u{200B}c", 2) == 4)
        #expect(ConsoleCells.width(0x200D) == 0)
        #expect(ConsoleCells.width(0x0007) == 0)
    }

    @Test func anEmojiTakesTwoCellsWhateverItIsMadeOf() {
        // A face, a face with a skin tone, and a family joined by zero-width joiners: each two cells
        for emoji in ["\u{1F600}", "\u{1F44D}\u{1F3FD}", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"] {
            #expect(end(emoji + "a", 2) == emoji.utf16.count)
            #expect(end(emoji, 1) == 0)
        }
        // A flag, two regional indicators, takes the one cell the desktop gives a regional indicator
        let flag = "\u{1F1EB}\u{1F1F7}"
        #expect(end(flag + flag, 1) == flag.utf16.count)
        #expect(end(flag + flag + "a", 2) == 2 * flag.utf16.count)
    }

    @Test func aZeroWidthJoinerJoinsALetterToNothingAfterIt() {
        // A letter and a joiner, then a tab, which still runs to the stop, and a letter: nine cells
        #expect(end("a\u{200D}\tb", 8) == 3)
        #expect(end("a\u{200D}\tb", 9) == 4)
        // A letter and a joiner, then a CJK character, which still takes two cells of its own
        #expect(end("a\u{200D}\u{4E2D}", 2) == 2)
        #expect(end("a\u{200D}\u{4E2D}", 3) == 3)
    }

    @Test func aSymbolDrawnAsAnEmojiTakesTwoCells() {
        // A smiling face symbol takes one; followed by U+FE0F, which asks for its emoji form, two
        #expect(end("\u{263A}a", 2) == 2)
        #expect(end("\u{263A}\u{FE0F}a", 1) == 0)
        #expect(end("\u{263A}\u{FE0F}a", 2) == 2)
        // A keycap: a digit, U+FE0F and U+20E3; a letter with U+FE0F has no emoji form and stays one
        #expect(end("1\u{FE0F}\u{20E3}", 1) == 0)
        #expect(end("\u{00E9}\u{FE0F}a", 1) == 2)
        // A squared A outside the BMP, U+1F170: one cell, two with U+FE0F
        #expect(end("\u{1F170}a", 1) == 2)
        #expect(end("\u{1F170}\u{FE0F}a", 1) == 0)
        #expect(end("\u{1F170}\u{FE0F}a", 2) == 3)
    }

    @Test func aTabRunsToTheNextStop() {
        #expect(end("ab\tc", 7) == 2)
        #expect(end("ab\tc", 8) == 3)
        #expect(end("\t\tc", 16) == 2)
        #expect(end("\t\tc", 17) == 3)
        #expect(end("\t\t", 15) == 1)
    }
}
