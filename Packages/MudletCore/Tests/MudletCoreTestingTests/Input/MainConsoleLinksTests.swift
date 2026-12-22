import MudletCore
import MudletCoreTesting
import Testing

// What the main console keeps of its links, against the fake engine: Android's ConsoleLinksTest (instrumented)
@MainActor @Suite struct MainConsoleLinksTests {
    private static let link = 7

    private func engine(_ tooltip: String, menu: Bool = true) -> FakeEngine {
        let engine = FakeEngine()
        engine.links[Self.link] = ConsoleLink(tooltip: tooltip, menu: menu)
        return engine
    }

    @Test func aLinkIsAskedAboutOnceAndFollowedWithNoWindow() {
        let engine = engine("walk north")
        var flushed = 0
        let links = MainConsoleLinks(engine: engine) { flushed += 1 }
        #expect(links.info(Self.link) == nil)
        links.request(Self.link)
        #expect(links.info(Self.link)?.tooltip == "walk north")
        // Once asked, it is not asked again as the line is drawn again with the answer
        engine.links[Self.link]?.tooltip = "run north"
        links.request(Self.link)
        #expect(links.info(Self.link)?.tooltip == "walk north")

        #expect(!links.follow(Self.link, item: nil))
        #expect(!links.follow(Self.link, item: 2))
        #expect(engine.calls == ["followLink(\(Self.link))", "followLink(\(Self.link))"])
        #expect(flushed == 2)
        // A refusal is only the log's
        engine.links[Self.link]?.disabled = true
        #expect(!links.follow(Self.link, item: nil))
        #expect(engine.calls.count == 2)
    }

    @Test func onlyALinkRefusedForGmcpIsSaidToHaveSentNothing() {
        let engine = engine("target the rat")
        let links = MainConsoleLinks(engine: engine)
        #expect(!links.follow(Self.link, item: nil))
        engine.gmcpLinks = [Self.link]
        #expect(links.follow(Self.link, item: nil))
        engine.links[Self.link]?.disabled = true
        #expect(!links.follow(Self.link, item: nil), "a link the game turned off says nothing, as on desktop")
        #expect(UnsentLink(setting: false, connected: false) == .settingOff, "connecting alone would not help")
        #expect(UnsentLink(setting: true, connected: false) == .notConnected)
        #expect(UnsentLink(setting: true, connected: true) == .gameWithoutGmcp)
    }

    @Test func linksChangedAsksAgainAboutTheLinksItNamesAndALinkLetGoOfLosesItsAnswer() {
        let engine = engine("walk north")
        let links = MainConsoleLinks(engine: engine)
        links.request(Self.link)
        #expect(links.info(Self.link)?.tooltip == "walk north")

        // Another link's change asks nothing; this one's asks again, and the new answer replaces the old
        engine.links[Self.link] = ConsoleLink(tooltip: "run north", menu: false)
        links.linksChanged([Self.link + 1])
        links.request(Self.link)
        #expect(links.info(Self.link)?.tooltip == "walk north")
        let changes = links.changes
        links.linksChanged([Self.link])
        #expect(links.changes == changes + 1, "the lines shown ask again")
        links.request(Self.link)
        #expect(links.info(Self.link) == ConsoleLink(tooltip: "run north", menu: false))

        // Any link may have changed: asked again. One the engine no longer holds is read by its own text, and not asked again
        engine.links[Self.link] = nil
        links.linksChanged([])
        links.request(Self.link)
        #expect(links.info(Self.link) == nil)
        engine.links[Self.link] = ConsoleLink(tooltip: "walk north")
        links.request(Self.link)
        #expect(links.info(Self.link) == nil)
    }
}
