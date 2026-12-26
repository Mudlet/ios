import Foundation
import MudletCore
import Testing

@testable import Mudlet

// The licence list the app bundles reads, names only texts it carries, and lists this app, Mudlet and Qt
@MainActor
struct AboutTests {
    // Unit tests run inside the app, whose bundle is the main one
    let bundle = Bundle.main

    @Test func theBundledLicenceListHasEveryTextItNames() throws {
        guard case .loaded(let components) = LicenceListState.load(from: bundle) else {
            Issue.record("the licence list did not load")
            return
        }
        #expect(Set(components.map(\.id)).isSuperset(of: ["mudlet-ios", "mudlet", "qt"]))
        for component in components {
            for id in component.texts {
                #expect(
                    LicenceListState.text(id, from: bundle) != nil, "\(component.id) names \(id), which has no text")
            }
        }
        #expect(components.first { $0.id == "mudlet-ios" }?.licence == "GPL-3.0-or-later")
    }

    // Some of what the engine brings, which scripts/check-licences.py holds to what the build pins
    @Test func theLicenceListHasTheEnginesLibrariesAndTheCodeInsideQt() throws {
        let components = LicenceListState.load(from: bundle).components
        let ids = Set(components.map(\.id))
        #expect(ids.isSuperset(of: ["lua51", "pcre2", "sqlite", "hunspell", "qtkeychain", "ttf-bitstream-vera-1.10"]))
        let insideQt = Set(components.filter { $0.group == .qt }.map(\.id))
        #expect(insideQt.isSuperset(of: ["qt-qtmultimedia-ffmpeg", "qt-qtbase-harfbuzz-ng", "qt-qtbase-freetype"]))
    }

    @Test func eachHelpLinkIsAWebPage() {
        for link in HelpLink.all {
            #expect(link.url.scheme == "https")
        }
    }

    // As Android's: the source of the exact Mudlet the engine was built from, the repository where that is not known
    @Test func theMudletSourceIsTheEnginesCommit() {
        let commit = "1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b"
        #expect(
            HelpLink.mudletSource(commit: commit).absoluteString == "https://github.com/Mudlet/Mudlet/tree/" + commit)
        #expect(HelpLink.mudletSource(commit: "") == HelpLink.mudletSource)
    }

    @Test func theAppsSourceIsOfTheCommitItWasBuiltFrom() {
        let commit = "5b750ce2b560a6abd12cde0db1da6df932450ad7f2c27ba8856ede0073d3d12c"
        #expect(HelpLink.appSource(commit: commit).absoluteString == "https://github.com/Mudlet/ios/tree/" + commit)
        #expect(HelpLink.appSource(commit: "") == HelpLink.appSource, "a build of Xcode's")
        #expect(HelpLink.appSource(commit: commit + "-dirty") == HelpLink.appSource, "which no commit has")
        #expect(
            HelpLink.appSource(commit: String(commit.prefix(40))) == HelpLink.appSource, "which GitHub does not find")
    }

    @Test func aLicenceKeepsAReadableColumnOnAWideScreen() {
        #expect(LicenceView.margin(width: 1024, readable: 672) == 176)
    }

    @Test func aLicenceKeepsTheListsOwnMarginWhereTheColumnWouldBeWider() {
        #expect(LicenceView.margin(width: 700, readable: 672) == nil)
        #expect(LicenceView.margin(width: 672, readable: 672) == nil)
        #expect(LicenceView.margin(width: 400, readable: 672) == nil)
    }

    @Test func theQtNoticeLinksTheSourceTheLicenceListGives() throws {
        guard case .loaded(let components) = LicenceListState.load(from: bundle) else {
            Issue.record("the licence list did not load")
            return
        }
        let qt = try #require(components.first { $0.id == "qt" })
        #expect(qt.version == HelpLink.qtVersion)
        #expect(qt.source == HelpLink.qtSource.absoluteString)
    }

    @Test func theMitTextIsZipFoundationsWording() throws {
        let text = try #require(LicenceListState.text("MIT", from: bundle))
        #expect(text.contains("this permission notice shall be included"))
        #expect(!text.contains("including the next paragraph"))
    }

    @Test func aBundleWithoutTheListReadsAsMissing() {
        guard case .missing = LicenceListState.load(from: Bundle(for: TestBundleMarker.self)) else {
            Issue.record("a bundle without notices.json did not read as missing")
            return
        }
    }
}

// A class of the test bundle's own, whose bundle carries none of the app's resources
private final class TestBundleMarker {}
