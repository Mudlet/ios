import Foundation
import Testing

@testable import MudletCore

// A script's openUrl() and openWebPage(): Android's ScriptWebPages
struct ScriptWebPagesTests {
    private func url(_ text: String) throws -> URL { try #require(URL(string: text)) }

    @Test func onlyWebAndMailLinksOpenInAnyCase() throws {
        var opened: [URL] = []
        for link in [
            "https://mudlet.org", "HTTP://mudlet.org", "mailto:a@b.example", "file:///etc/hosts",
            "telnet://game.example", "javascript:alert(1)",
        ] {
            var pages = ScriptWebPages()
            _ = pages.open(try url(link)) {
                opened.append($0); return true
            }
        }
        // The scheme lower case, as Android's normalizeScheme() hands it over, which the app iOS picks matches
        #expect(
            opened.map(\.absoluteString) == ["https://mudlet.org", "http://mudlet.org", "mailto:a@b.example"])
    }

    @Test func onePageOpensEachTimeThePlayerComesBack() throws {
        var pages = ScriptWebPages()
        let page = try url("https://mudlet.org")
        #expect(pages.open(page) { _ in true })
        #expect(!pages.open(page) { _ in true })
        pages.resumed()
        #expect(pages.open(page) { _ in true })
    }

    @Test func nothingOpensWithoutTheGamesScreenInFront() throws {
        var pages = ScriptWebPages()
        #expect(!pages.open(try url("https://mudlet.org"), opener: nil))
    }

    @Test func aPageThatCouldNotOpenLeavesTheNextFree() throws {
        var pages = ScriptWebPages()
        let page = try url("https://mudlet.org")
        #expect(!pages.open(page) { _ in false })
        #expect(pages.open(page) { _ in true })
    }
}
