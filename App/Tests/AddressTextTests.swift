import Testing

@testable import Mudlet

struct AddressTextTests {
    @Test func anAddressCanBreakAfterEachCharacter() {
        #expect(AddressText.unhyphenated("a.b:23") == "a\u{200B}.\u{200B}b\u{200B}:\u{200B}2\u{200B}3")
        #expect(AddressText.unhyphenated("") == "")
        // A letter keeps its mark
        #expect(AddressText.unhyphenated("e\u{301}.b") == "e\u{301}\u{200B}.\u{200B}b")
    }
}
