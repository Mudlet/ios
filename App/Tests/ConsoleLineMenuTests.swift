import Testing

@testable import Mudlet

struct ConsoleLineMenuTests {
    @Test func aLineWithTextHasTheMenu() {
        #expect(ConsoleLineMenu.offered(for: "You see a sword."))
        #expect(ConsoleLineMenu.offered(for: "  > "))
    }

    @Test func aBlankLineHasNone() {
        #expect(!ConsoleLineMenu.offered(for: ""))
        #expect(!ConsoleLineMenu.offered(for: "   "))
        #expect(!ConsoleLineMenu.offered(for: "\t \u{00A0}"))
    }
}
