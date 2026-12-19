import Foundation
import Testing

@testable import Mudlet

@MainActor
struct HiddenGamesTests {
    @Test func hiddenGamesAreKeptUnderAndroidsName() throws {
        let suite = "HiddenGamesTests"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        HiddenGames(defaults: defaults).hide("Achaea")
        HiddenGames(defaults: defaults).hide("Aardwolf")
        #expect(defaults.stringArray(forKey: "hiddenGames") == ["Aardwolf", "Achaea"])

        let hidden = HiddenGames(defaults: defaults)
        hidden.show(["Achaea"])
        #expect(hidden.names == ["Aardwolf"])
        #expect(HiddenGames(defaults: defaults).names == ["Aardwolf"])
    }

    // An iPad's two windows each have a list: one's hide keeps the other's
    @Test func twoListsKeepEachOthersHiddenGames() throws {
        let suite = "HiddenGamesTwoWindowsTests"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = HiddenGames(defaults: defaults)
        let second = HiddenGames(defaults: defaults)
        first.hide("Achaea")
        second.hide("Aardwolf")
        #expect(defaults.stringArray(forKey: "hiddenGames") == ["Aardwolf", "Achaea"])
    }
}
