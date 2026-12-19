import Testing
@testable import MudletCore

struct ScriptAnnouncementTests {
    @Test func theFrontGamesIsSaidAsItIs() throws {
        let said = try #require(ScriptAnnouncement("Hungry.", assertive: false, game: "Avalon", front: "Avalon"))
        #expect(said.text == "Hungry.")
        #expect(said.game == nil)
        #expect(!said.assertive)
    }

    @Test func theFrontGamesAssertiveOneInterrupts() throws {
        let said = try #require(ScriptAnnouncement("Run!", assertive: true, game: "Avalon", front: "Avalon"))
        #expect(said.assertive)
    }

    @Test func anotherGamesNamesItAndNeverInterrupts() throws {
        let said = try #require(ScriptAnnouncement("Run!", assertive: true, game: "Avalon", front: "Discworld"))
        #expect(said.text == "Run!")
        #expect(said.game == "Avalon")
        #expect(!said.assertive, "the front game's speech goes on")
    }

    @Test func withNoGameInFrontEachIsNamed() throws {
        let said = try #require(ScriptAnnouncement("Run!", assertive: false, game: "Avalon", front: nil))
        #expect(said.game == "Avalon")
    }

    @Test func blankTextSaysNothing() {
        #expect(ScriptAnnouncement(" \t\n", assertive: true, game: "Avalon", front: "Avalon") == nil)
        #expect(ScriptAnnouncement("", assertive: false, game: "Avalon", front: "Discworld") == nil)
    }
}
