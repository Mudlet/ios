import Foundation
import MudletCore
import Testing

@testable import Mudlet

// The release notes the Changelog shows are in the app, and their example is not taken for a release
struct ChangelogTests {
    @Test func theAppCarriesItsReleaseNotes() async throws {
        let url = try #require(Bundle.main.url(forResource: ReleaseNotes.asset, withExtension: nil))
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.hasPrefix("# Release notes"))
        let releases = await ChangelogView.load(url)
        #expect(!releases.contains { $0.version == "x.y.z" })
        #expect(releases.allSatisfy { !$0.lines.isEmpty })
    }
}
