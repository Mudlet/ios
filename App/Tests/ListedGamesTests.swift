import Foundation
import Testing

@testable import Mudlet

struct ListedGamesTests {
    private let games = ListedGames.load()

    @Test func theAppHasMudletsGamesWithTheirLogos() throws {
        #expect(games.count == 46)
        let achaea = try #require(games.first { $0.name == "Achaea" })
        #expect(achaea.host == "achaea.com")
        let icon = try #require(ListedGames.iconURL(of: achaea))
        #expect(FileManager.default.fileExists(atPath: icon.path))
    }

    @Test func theyAreSortedAsTheLanguageSortsThem() {
        let names = games.map(\.name)
        #expect(names == names.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        #expect(names != names.sorted { $0 > $1 })
    }

    @Test func theSummaryIsTheFirstParagraph() throws {
        let json = """
            {"games": [{"name": "G", "host": "g.org", "port": 23, "tls": false, "links": [],
              "description": " First.\\n\\nSecond.", "icon": "g.webp"}]}
            """
        let game = try #require(try ListedGames.parse(Data(json.utf8)).first)
        #expect(game.summary == "First.")
        #expect(game.paragraphs == ["First.", "Second."])
        #expect(game.alternateHosts.isEmpty)
    }

    @Test func aDeletedProfileStaysAsTheListedGameOfItsName() throws {
        let json = """
            {"games": [{"name": "Game", "host": "game.org", "port": 4000, "tls": false, "links": [],
              "description": "", "icon": "g.webp"}]}
            """
        let games = try ListedGames.parse(Data(json.utf8))
        #expect(ListedGames.stays(deleted: "game", games: games, profiles: [])?.name == "Game")
        #expect(ListedGames.stays(deleted: "Mine", games: games, profiles: []) == nil, "a game of another name")
        let atItsAddress = ProfileAddress(name: "Other", host: "game.org", port: 4000)
        #expect(
            ListedGames.stays(deleted: "Game", games: games, profiles: [atItsAddress]) == nil,
            "a profile at its address is the game still, so it is not offered")
    }

    @Test func aProfileIsTheGameByNameOrByAddress() throws {
        let json = """
            {"games": [{"name": "Game", "host": "game.org", "port": 4000, "tls": false, "links": [],
              "description": "", "icon": "g.webp", "alternateHosts": ["old.game.org"]}]}
            """
        let games = try ListedGames.parse(Data(json.utf8))
        let byName = ProfileAddress(name: "game", host: "elsewhere.org", port: 23)
        let byAlternateHost = ProfileAddress(name: "Mine", host: " OLD.game.org ", port: 4000)
        let otherPort = ProfileAddress(name: "Mine", host: "game.org", port: 4001)
        #expect(ListedGames.offered(games, profiles: [byName]).isEmpty)
        #expect(ListedGames.offered(games, profiles: [byAlternateHost]).isEmpty)
        #expect(ListedGames.offered(games, profiles: [otherPort]).map(\.name) == ["Game"])
        #expect(
            ListedGames.hiddenWithProfile(games, profiles: [byName], hidden: ["Game", "Gone"]) == ["Game"])
    }
    /// A search finds a game by its name first, then by what it says of itself, with the players' accents and case aside
    @Test func aSearchFindsNamesThenDescriptions() throws {
        let json = """
            {"games": [
              {"name": "Alpha", "host": "a.org", "port": 1, "tls": false, "links": [],
               "description": "Dragons.\\n\\nAnd a café.", "icon": "a.webp"},
              {"name": "Beta", "host": "b.org", "port": 2, "tls": false, "links": [],
               "description": "Space.", "icon": "b.webp"},
              {"name": "Dragon's Den", "host": "c.org", "port": 3, "tls": false, "links": [],
               "description": "Dragons too.", "icon": "c.webp"}]}
            """
        let games = try ListedGames.parse(Data(json.utf8))
        func found(_ query: String) -> [String] { ListedGames.search(games, for: query).map(\.name) }
        #expect(found("  ") == ["Alpha", "Beta", "Dragon's Den"])
        #expect(found(" dragon ") == ["Dragon's Den", "Alpha"], "the one of that name first, and once")
        #expect(found("CAFE") == ["Alpha"], "past the paragraph the list shows")
        #expect(found("b.org").isEmpty, "not by its address, as on Android")
    }

    @Test func aProfilesGameIsThatOfItsNameBeforeThatAtItsAddress() throws {
        let json = """
            {"games": [
              {"name": "Old", "host": "game.org", "port": 4000, "tls": false, "links": [],
               "description": "", "icon": "o.webp"},
              {"name": "New", "host": "new.org", "port": 4000, "tls": false, "links": [],
               "description": "", "icon": "n.webp"}]}
            """
        let games = try ListedGames.parse(Data(json.utf8))
        func game(_ name: String, _ host: String) -> String? {
            ListedGames.game(of: ProfileAddress(name: name, host: host, port: 4000), in: games)?.name
        }
        #expect(game("new", "game.org") == "New")
        #expect(game("Mine", "game.org") == "Old")
        #expect(game("Mine", "elsewhere.org") == nil)
    }
}

/// How the start screen lays out the player's own games
struct StartGamesTests {
    private func lay(
        _ profiles: [String], open: [String] = [], front: String? = nil, opening: String? = nil, last: String? = nil
    ) -> StartGames {
        StartGames(profiles: profiles, open: open, front: front, opening: opening, lastPlayed: last)
    }

    @Test func theGameInFrontIsLargeThenTheOthersOpenThenTheRest() {
        let games = lay(["C", "A", "B", "D"], open: ["A", "B"], front: "B", last: "C")
        #expect(games.large == "B")
        #expect(games.largeIsOpen)
        #expect(games.open == ["A"])
        #expect(games.others == ["C", "D"])
    }

    @Test func withNoneOpenTheOneLastPlayedIsLarge() {
        // The engine puts a profile only just added first
        let games = lay(["Added", "Played"], last: "played")
        #expect(games.large == "Played")
        #expect(!games.largeIsOpen)
        #expect(games.open.isEmpty)
        #expect(games.others == ["Added"])
    }

    @Test func theOneATapIsOpeningIsLargeAtOnce() {
        #expect(lay(["A", "B"], opening: "B", last: "A").large == "B")
        #expect(lay(["A", "B"], open: ["A"], front: "A", opening: "B").large == "A", "not over a game open")
    }

    @Test func withNonePlayedTheEnginesFirstIsLarge() {
        #expect(lay(["A", "B"], last: "Gone").large == "A")
        #expect(lay([]).large == nil)
    }
}
