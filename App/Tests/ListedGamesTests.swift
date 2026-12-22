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
}
