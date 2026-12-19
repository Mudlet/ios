import StoreKit
import Testing

@testable import Mudlet

// Where the app says its updates come from, by where StoreKit says the copy came from
struct UpdatesTests {
    @Test func eachSourceIsWhereStoreKitSaysTheCopyCameFrom() {
        #expect(UpdateSource(.production) == .appStore)
        #expect(UpdateSource(.sandbox) == .testFlight)
        #expect(UpdateSource(.xcode) == .fromSource)
        #expect(UpdateSource(nil) == .fromSource)
    }

    @Test func itsLinksOpenTestFlightAndTheReleases() {
        #expect(UpdateSource.testFlightApp.scheme == "itms-beta")
        #expect(UpdateSource.releases.absoluteString == "https://github.com/Mudlet/ios/releases")
    }
}
