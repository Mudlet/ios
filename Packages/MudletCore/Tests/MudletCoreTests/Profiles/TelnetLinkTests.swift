import MudletCore
import Testing

// A `telnet://` link read as desktop's parseTelnetUri reads it, every link that is no game's address refused, and the
// profile or game of Mudlet's it is for
struct TelnetLinkTests {
    private struct Game: TelnetLinkGame, Equatable {
        var host: String
        var alternateHosts: [String]
        var port: Int
        var tls: Bool
    }

    private func link(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> TelnetLink {
        try #require(TelnetLink.parse(text), "\(text) refused", sourceLocation: sourceLocation)
    }

    private func refused(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(TelnetLink.parse(text) == nil, "\(text) is refused", sourceLocation: sourceLocation)
    }

    private func profile(_ name: String, _ host: String, _ port: Int, tls: Bool = false) -> Profile {
        Profile(name: name, host: host, port: port, tls: tls)
    }

    @Test func aLinkWithNoPortIsForTelnetsPortAndTelnetsForTls() throws {
        let plain = try link("telnet://achaea.com")
        #expect(plain.host == "achaea.com")
        #expect(plain.port == 23)
        #expect(!plain.tls)
        let secure = try link("telnets://achaea.com")
        #expect(secure.port == 992)
        #expect(secure.tls)
        #expect(try link("telnet://achaea.com:").port == 23)
    }

    @Test func readsThePortTheSchemeInAnyCaseAndIgnoresAPath() throws {
        let l = try link("TELNET://Achaea.COM.:4000/play?x=1#top")
        #expect(l.host == "achaea.com")
        #expect(l.port == 4000)
        #expect(l.address == "achaea.com:4000")
        #expect(try link("telnet://achaea.com:0023").port == 23)
        #expect(try link("telnet://achaea.com:65535").port == 65535)
        #expect(try link("telnet://achaea.com:1").port == 1)
    }

    @Test func keepsTheUserNameAndDropsThePassword() throws {
        let l = try link("telnet://hero:s3cret@achaea.com:23")
        #expect(l.login == "hero")
        #expect(!l.encode().contains("s3cret"), "the password is not kept")
        #expect(!l.description.contains("s3cret") && !l.description.contains("hero"), "nor shown")
        #expect(try link("telnet://H%C3%ABro%20x@achaea.com").login == "Hëro x")
        #expect(try link("telnet://achaea.com").login == "")
        #expect(try link("telnet://a%40b@achaea.com").login == "a@b", "a user name may hold an @ escaped")
    }

    @Test func aUnicodeHostIsReadAsTheNameItConnectsTo() throws {
        #expect(try link("telnet://bücher.example").host == "xn--bcher-kva.example")
        #expect(
            try link("telnet://straße.de").host == "xn--strae-oqa.de",
            "as desktop's Qt reads it, not Android's strasse.de")
        #expect(TelnetLink.parse("telnet://bü\u{200D}cher.example") == nil, "a joiner CONTEXTJ refuses, not dropped")
        #expect(
            try link("telnet://\u{646}\u{627}\u{645}\u{647}\u{200C}\u{627}\u{6CC}.example").host
                == "xn--mgba3gch31f060k.example",
            "a joiner CONTEXTJ allows is kept")
    }

    // As desktop's QUrl takes it: Qt's toAce allows "_" in a label
    @Test func aHostWithAnUnderscoreIsTaken() throws {
        #expect(try link("telnet://my_game.example.com").host == "my_game.example.com")
        #expect(try link("telnets://My_Game.Example.com.:4000").host == "my_game.example.com")
        #expect(try link("telnet://bü_cher.example").host == "xn--b_cher-3ya.example")
        #expect(try link("telnet://_game.example").newProfile(taken: [])?.name == "_game")
        #expect(try link("telnet://my_game.example").newProfile(taken: [])?.name == "My_game")
    }

    @Test func anUnderscoreMakesNoNumberAnAddress() throws {
        // inet_aton reads no number with "_", so these are names the resolver looks up, not addresses read another way
        #expect(try link("telnet://1_0.0.0.1").host == "1_0.0.0.1")
        #expect(try link("telnets://0x7f_.0.0.1").host == "0x7f_.0.0.1")
        #expect(try link("telnets://_1").host == "_1")
    }

    @Test func anAddressIsTakenForTelnetButNotForTls() throws {
        #expect(try link("telnet://192.0.2.1:4000").host == "192.0.2.1")
        let v6 = try link("telnet://[2001:DB8::1]:4000")
        #expect(v6.host == "2001:db8::1")
        #expect(v6.address == "[2001:db8::1]:4000")
        #expect(try link("telnet://[::ffff:192.0.2.1]").host == "::ffff:192.0.2.1")
        #expect(try link("telnet://[1:2:3:4:5:6:7:8]").host == "1:2:3:4:5:6:7:8")
        refused("telnets://192.0.2.1")
        refused("telnets://[2001:db8::1]")
    }

    @Test func refusesWhatIsNoTelnetLink() {
        refused("http://achaea.com")
        refused("telnetx://achaea.com")
        refused("achaea.com:23")
        refused("telnet:achaea.com")
        refused("")
    }

    @Test func refusesALinkWithNoHostOrABrokenOne() {
        refused("telnet://")
        refused("telnet://:23")
        refused("telnet://hero@")
        refused("telnet://a!b.example")
        refused("telnet://a_-.example")
        refused("telnet://a..b")
        refused("telnet://-a.example")
        refused("telnet://a%2eexample")
        refused("telnet://1.2.3")
        refused("telnet://256.0.0.1")
        refused("telnet://" + String(repeating: "a", count: 64) + ".example")
        refused("telnet://" + Array(repeating: "abc", count: 64).joined(separator: "."))  // over 253 characters
        refused("telnet://a<b>.example")
    }

    @Test func refusesAnAddressTheResolverWouldReadAsAnotherOne() throws {
        // inet_aton reads a part with a leading zero as octal and one with "0x" as hex, and takes one to four parts
        refused("telnet://010.0.0.1")
        refused("telnet://127.0.0.01")
        refused("telnet://00.0.0.0")
        refused("telnet://0x7f.0.0.1")
        refused("telnet://0X7F.0.0.1")
        refused("telnet://0x7f000001")
        refused("telnet://017700000001")
        refused("telnet://2130706433")
        refused("telnet://0x7f.1")
        refused("telnet://0x.0.0.1")
        refused("telnets://0x7f.0.0.1")
        refused("telnet://[::ffff:010.0.0.1]")
        #expect(try link("telnet://0.0.0.0").host == "0.0.0.0")
        #expect(try link("telnet://10.0.0.1").host == "10.0.0.1")
        #expect(try link("telnet://0x7f.example").host == "0x7f.example", "a name with a part like a number")
    }

    @Test func aDelimiterWithACombiningMarkStillEndsItsPart() throws {
        // Swift reads "/" or ":" and the mark after it as one Character; desktop's QUrl ends the part at the "/"
        let past = try link("telnet://good.example/\u{301}@evil.example")
        #expect(past.host == "good.example")
        #expect(past.login == "")
        let password = try link("telnet://hero:\u{301}pw@achaea.com")
        #expect(password.login == "hero", "the password is dropped")
        #expect(try link("telnet://achaea.com:23?\u{301}").host == "achaea.com")
        refused("telnet://achaea.com:\u{301}23")
    }

    @Test func refusesAPortThatIsNoNumberOrOutOfRange() {
        refused("telnet://achaea.com:0")
        refused("telnet://achaea.com:65536")
        refused("telnet://achaea.com:100000")
        refused("telnet://achaea.com:-1")
        refused("telnet://achaea.com:23a")
        refused("telnet://achaea.com:2:3")
        refused("telnet://achaea.com:+23")
    }

    @Test func refusesABrokenIpv6Address() {
        refused("telnet://2001:db8::1")
        refused("telnet://[2001:db8::1")
        refused("telnet://[2001:db8::1]x")
        refused("telnet://[2001:db8::1]:x")
        refused("telnet://[]")
        refused("telnet://[achaea.com]")
        refused("telnet://[1:2:3:4:5:6:7:8:9]")
        refused("telnet://[1:2:3:4:5:6:7]")
        refused("telnet://[1::2::3]")
        refused("telnet://[12345::1]")
        refused("telnet://[fe80::1%25eth0]")
        refused("telnet://[::1.2.3]")
    }

    @Test func refusesSpacesControlsBrokenEscapesAndAnOverlongLink() {
        refused("telnet://achaea.com :23")
        refused(" telnet://achaea.com")
        refused("telnet://achaea.com\n")
        refused("telnet://ach\u{0}aea.com")
        refused("telnet://he ro@achaea.com")
        refused("telnet://achaea.com/a b")
        refused("telnet://achaea.com ")
        refused("telnet://her%0Ao@achaea.com")
        refused("telnet://her%zzo@achaea.com")
        refused("telnet://hero%4@achaea.com")
        refused("telnet://hero%@achaea.com")
        refused("telnet://%C3%28@achaea.com")
        // Invisible, they would make the login differ from what the player reads, or turn the text round it
        refused("telnet://her%E2%80%AEo@achaea.com")
        refused("telnet://her%E2%80%8Eo@achaea.com")
        refused("telnet://her%E2%80%8Bo@achaea.com")
        refused("telnet://her%EF%BB%BFo@achaea.com")
        refused("telnet://her%E2%80%A8o@achaea.com")
        refused("telnet://her%E2%80%A9o@achaea.com")
        refused("telnet://her%C2%85o@achaea.com")
        refused("telnet://" + String(repeating: "h", count: 257) + "@achaea.com")
        refused("telnet://achaea.com/" + String(repeating: "x", count: 2048))
    }

    @Test func encodesToTheSameLink() throws {
        for text in [
            "telnet://achaea.com:23", "telnets://hëro%3Ax@achaea.com", "telnet://[2001:db8::1]:4000",
            "telnet://bücher.example", "telnet://H%C3%ABro%20x@achaea.com", "telnet://hero_1@my_game.example:4000",
            "telnets://bü_cher.example",
        ] {
            let l = try link(text)
            #expect(try link(l.encode()) == l, "\(text)")
        }
    }

    @Test func aLinkTakenEncodesToOneTakenAgain() throws {
        // Each "€" is three bytes, nine characters escaped
        for count in [200, 256] {
            let text = "telnet://" + String(repeating: "€", count: count) + "@achaea.com"
            if let taken = TelnetLink.parse(text) {
                #expect(TelnetLink.parse(taken.encode()) == taken, "\(count)")
            }
        }
        #expect(try link("telnet://" + String(repeating: "€", count: 200) + "@achaea.com").login.count == 200)
    }

    @Test func findsTheLastUsedProfileAtTheAddressInAnyCaseOrScript() throws {
        let profiles = [
            profile("Other", "achaea.com", 4000), profile("Mine", " ACHAEA.com ", 23),
            profile("Older", "achaea.com", 23),
        ]
        #expect(try link("telnet://achaea.com").profileIn(profiles)?.name == "Mine")
        #expect(try link("telnet://achaea.com:2323").profileIn(profiles) == nil)
        #expect(try link("telnet://achaea.org").profileIn(profiles) == nil)
        #expect(
            try link("telnet://xn--bcher-kva.example").profileIn([profile("Books", "Bücher.example", 23)])?.name
                == "Books")
        let streets = [profile("Double", "strasse.de", 23), profile("Sharp", "STRAẞE.de", 23)]
        #expect(try link("telnet://straße.de").profileIn(streets)?.name == "Sharp", "strasse.de is another host")
        #expect(try link("telnet://strasse.de").profileIn(streets)?.name == "Double")
        #expect(try link("telnet://xn--strae-oqa.de").profileIn(streets)?.name == "Sharp")
        #expect(
            try link("telnet://bücher.example").profileIn([profile("Joined", "bü\u{200D}cher.example", 23)]) == nil,
            "a profile at a host CONTEXTJ refuses is at no host a link names")
    }

    @Test func findsTheProfileAtAHostWithAnUnderscore() throws {
        let profiles = [profile("Other", "mygame.example.com", 23), profile("Mine", " My_Game.example.com ", 23)]
        #expect(try link("telnet://my_game.example.com").profileIn(profiles)?.name == "Mine")
        #expect(try link("telnet://mygame.example.com").profileIn(profiles)?.name == "Other")
        #expect(try link("telnet://bü_cher.example").profileIn([profile("Books", "BÜ_cher.example", 23)]) != nil)
        #expect(
            try link("telnet://bü_cher.example").profileIn([profile("Ace", "xn--b_cher-3ya.example", 23)]) != nil,
            "a profile at the host's ASCII form")
        #expect(try link("telnet://my-game.example.com").profileIn(profiles) == nil)
    }

    @Test func aTlsLinkTakesOnlyAProfileThatConnectsSecurely() throws {
        let plain = profile("Plain", "stickmud.com", 8443)
        let secure = profile("Secure", "stickmud.com", 8443, tls: true)
        #expect(try link("telnets://stickmud.com:8443").profileIn([plain]) == nil)
        #expect(try link("telnets://stickmud.com:8443").profileIn([plain, secure])?.name == "Secure")
        #expect(
            try link("telnet://stickmud.com:8443").profileIn([secure])?.name == "Secure",
            "a plain link may connect securely")
    }

    @Test func findsMudletsGameAtAnyOfItsHosts() throws {
        let game = Game(host: "game.example", alternateHosts: ["alt.game.example"], port: 4000, tls: false)
        #expect(try link("telnet://ALT.game.example:4000").gameIn([game]) == game)
        #expect(try link("telnet://game.example:4000").gameIn([game]) == game)
        #expect(try link("telnet://game.example:23").gameIn([game]) == nil)
        #expect(try link("telnets://game.example:4000").gameIn([game]) == nil)
    }

    @Test func anIpv6LinkFindsTheProfileAndGameAtTheSameAddressWrittenAnyWay() throws {
        let profiles = [profile("Other", "2001:db8::2", 4000), profile("Six", " [2001:DB8:0:0::1] ", 4000)]
        #expect(try link("telnet://[2001:db8::1]:4000").profileIn(profiles)?.name == "Six")
        #expect(try link("telnet://[2001:db8:0:0:0:0:0:1]:4000").profileIn(profiles)?.name == "Six")
        #expect(try link("telnet://[2001:db8::3]:4000").profileIn(profiles) == nil)
        #expect(try link("telnet://[::ffff:c000:201]").profileIn([profile("Mapped", "::ffff:192.0.2.1", 23)]) != nil)
        #expect(try link("telnet://[::1]").profileIn([profile("Name", "localhost", 23)]) == nil)
        #expect(try link("telnet://achaea.com").profileIn([profile("Six", "::1", 23)]) == nil)
        let game = Game(host: "game.example", alternateHosts: ["2001:db8::1"], port: 4000, tls: false)
        #expect(try link("telnet://[2001:0db8::0001]:4000").gameIn([game]) == game)
    }

    @Test func aNewProfilesNameIsOneAProfileMayHave() throws {
        for text in [
            "telnet://[::1]", "telnet://[2001:db8::1]:4000", "telnet://[::ffff:192.0.2.1]", "telnet://192.0.2.1",
            "telnet://bücher.example", "telnet://achaea.com", "telnet://_game.example", "telnet://my_game.example",
        ] {
            let name = try #require(try link(text).newProfile(taken: [String]())?.name)
            #expect(Profile.newNameProblem(name) == "", "\(text) named \(name)")
            let next = try #require(try link(text).newProfile(taken: [name])?.name)
            #expect(Profile.newNameProblem(next) == "", "\(text) named \(next)")
        }
    }

    @Test func namesANewProfileAfterTheHostAsDesktopDoes() throws {
        let new = try link("telnets://hero:pw@achaea.com:6000").newProfile(taken: [String]())
        #expect(
            new
                == Profile(
                    name: "Achaea", host: "achaea.com", port: 6000, tls: true, login: "hero", autoReconnect: false))
        #expect(try link("telnet://achaea.com").newProfile(taken: ["ACHAEA"])?.name == "Achaea-2")
        #expect(try link("telnet://achaea.com").newProfile(taken: ["achaea", "Achaea-2"])?.name == "Achaea-3")
        #expect(try link("telnet://192.0.2.1").newProfile(taken: [String]())?.name == "192")
        #expect(try link("telnet://[::1]").newProfile(taken: [String]()) != nil)
        #expect(
            try link("telnet://a.example").newProfile(taken: ["A"] + (2..<100).map { "A-\($0)" }) == nil, "none free")
    }
}
