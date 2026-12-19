import Foundation
import Testing

@testable import MudletCore

// What a link from outside the app leads to: Android's GameLinkPrompt
struct GameLinkTargetTests {
    private struct Game: TelnetLinkGame, Equatable {
        var name = "Achaea"
        var host = "achaea.com"
        var alternateHosts: [String] = []
        var port = 23
        var tls = false
    }

    @Test func theProfileAtTheAddressComesBeforeMudletsGameThere() throws {
        let link = try #require(TelnetLink.parse("telnet://achaea.com"))
        let profile = Profile(name: "Mine", host: "achaea.com", port: 23)
        guard case .profile(let found) = link.target(profiles: [profile], offered: [Game()], gameNames: ["Achaea"])
        else {
            Issue.record("not the profile")
            return
        }
        #expect(found == profile)
    }

    @Test func mudletsGameIsOfferedWhenThePlayerHasNoProfileThere() throws {
        let link = try #require(TelnetLink.parse("telnet://achaea.com:23"))
        guard case .game(let game) = link.target(profiles: [], offered: [Game()], gameNames: ["Achaea"]) else {
            Issue.record("not the game")
            return
        }
        #expect(game == Game())
    }

    @Test func anyOtherAddressIsANewProfileNamedNoneOfTheProfilesNorGames() throws {
        let link = try #require(TelnetLink.parse("telnet://achaea.example:4000"))
        let target = link.target(
            profiles: [Profile(name: "Achaea", host: "elsewhere")], offered: [Game]([]), gameNames: ["Achaea-2"])
        guard case .newProfile(let profile) = target else {
            Issue.record("not a new profile")
            return
        }
        #expect(profile?.name == "Achaea-3")
        #expect(profile?.host == "achaea.example")
        #expect(profile?.port == 4000)
    }
}

// A link from another app, as iOS hands it over
struct OpenedTelnetLinkTests {
    @Test func aUnicodeHostIsReadWhetherOrNotItComesPercentEncoded() throws {
        for text in ["telnet://xn--exmple-cua.com:4000", "telnet://ex%C3%A4mple.com:4000"] {
            let url = try #require(URL(string: text))
            let link = try #require(TelnetLink.parse(url), "\(text)")
            #expect(link.host == "xn--exmple-cua.com")
            #expect(link.port == 4000)
        }
    }

    @Test func aDelimiterPercentEncodedInTheHostIsNoPartOfTheAddress() throws {
        for text in [
            "telnet://game.example%3A4000", "telnet://ann%40evil.example", "telnet://evil.example%2F.good.example",
            "telnet://evil.example%23x", "telnet://evil.example%3Fx",
        ] {
            let url = try #require(URL(string: text))
            #expect(TelnetLink.parse(url) == nil, "\(text)")
        }
    }

    @Test func aLoginAndAnAsciiHostComeThroughAsTheyAre() throws {
        let url = try #require(URL(string: "telnets://ann@game.example"))
        let link = try #require(TelnetLink.parse(url))
        #expect(link.login == "ann")
        #expect(link.tls)
        #expect(link.port == 992)
    }
}
