import Testing
@testable import MudletCore

/// How the Logging page names a game's logs, as Mudlet's `setConfig()` takes them (Mudlet/Mudlet#13043)
struct LogNamingTests {
    @Test func theFormatsAreTheOnesMudletTakes_inItsPreferencesOrder() {
        #expect(
            LogNameFormat.allCases.map(\.mudletValue) == ["yyyy-MM-dd#HH-mm-ss", "yyyy-MM-ddTHH-mm-ss", "yyyy-MM-dd", "yyyy-MM", ""]
        )
    }

    @Test func aNameWithASeparatorIsRefused_asMudletRefusesIt() {
        for name in ["../Raid", "logs/Raid", "C:\\Raid", "\\", "/"] { #expect(logFileNameRefused(name), "\(name)") }
        for name in ["", "Raid", "Raid log 2", "raid.old", "Überfall", "..", "a:b"] { #expect(!logFileNameRefused(name), "\(name)") }
    }

    @Test func aLogEndsAsHtmlDecides() {
        #expect(logFileExtension(html: true) == ".html")
        #expect(logFileExtension(html: false) == ".txt")
    }
}
