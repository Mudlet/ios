import SwiftUI
import Testing

@testable import Mudlet

/// The input line's text with its cursor and selection
@MainActor
struct TypedLineTests {
    private func cursor(_ line: TypedLine, at offset: Int) {
        line.selection = TextSelection(insertionPoint: String.Index(utf16Offset: offset, in: line.text))
    }

    @Test func theCursorIsAtTheEndUntilTheFieldSays() {
        let line = TypedLine()
        line.text = "look"
        #expect(line.selected == 4..<4)
        cursor(line, at: 1)
        #expect(line.selected == 1..<1)
        // The text goes first, the selection after it: for a moment that is of a longer text
        line.text = ""
        #expect(line.selected == 0..<0)
    }

    @Test func aLinePutInHasTheCursorAtItsEndOrIsSelectedWhole() {
        let line = TypedLine()
        line.put("åk häst 🐎")
        #expect(line.selected == 10..<10)
        #expect(!line.selectedWhole)
        line.put("åk häst 🐎", whole: true)
        #expect(line.selected == 0..<10)
        #expect(line.selectedWhole)
        line.put("", whole: true)
        #expect(!line.selectedWhole, "an empty line has nothing to replace")
    }

    @Test func aKeyIsTypedAtTheCursorAndInPlaceOfTheSelection() {
        let line = TypedLine()
        line.text = "lok 🐎"
        cursor(line, at: 1)
        line.insert("o")
        #expect(line.text == "look 🐎")
        #expect(line.selected == 2..<2)
        line.put("look", whole: true)
        line.insert("n")
        #expect(line.text == "n")
        #expect(line.selected == 1..<1)
    }

    @Test func textRunsTheWayOfItsFirstLetter() {
        #expect(!InputLine.writtenFromTheRight("look", else: true))
        #expect(InputLine.writtenFromTheRight("12 שלום look", else: false))
        #expect(InputLine.writtenFromTheRight("مرحبا", else: false))
        #expect(InputLine.writtenFromTheRight("12", else: true))
        #expect(!InputLine.writtenFromTheRight("", else: false))
    }
}
