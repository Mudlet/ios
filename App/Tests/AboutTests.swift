import Foundation
import Testing

@testable import Mudlet

// The licence list the app bundles reads, names only texts it carries, and lists this app, Mudlet and Qt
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

    @Test func eachHelpLinkIsAWebPage() {
        for link in HelpLink.all {
            #expect(link.url.scheme == "https")
        }
    }

    @Test func aLicenceKeepsAReadableColumnOnAWideScreen() {
        #expect(LicenceView.margin(width: 1024, readable: 672) == 176)
        #expect(LicenceView.margin(width: 672, readable: 672) == 0)
        #expect(LicenceView.margin(width: 400, readable: 672) == 0)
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
