import Testing

@testable import MudletCore

// Whether the input line's buttons go beside its field or under it
@Suite struct InputLineRowTests {
    // An iPhone 17's line, 402 points less the padding, with its five 44-point buttons 4 apart: beside the field they
    // left it 130 points
    @Test func aPhonesLineTakesItsButtonsUnderTheField() {
        #expect(!InputLineRow.beside(width: 370, buttons: 5 * 44 + 4 * 4, spacing: 4))
    }

    @Test func aWideLineKeepsThemBeside() {
        #expect(InputLineRow.beside(width: 1000, buttons: 5 * 44 + 4 * 4, spacing: 4))
        #expect(InputLineRow.beside(width: 718, buttons: 5 * 44 + 4 * 4, spacing: 4), "an iPhone 17 on its side")
    }

    @Test func theFieldKeepsAtLeastHalfTheLine() {
        #expect(InputLineRow.beside(width: 200, buttons: 96, spacing: 4))
        #expect(!InputLineRow.beside(width: 200, buttons: 97, spacing: 4))
    }
}
