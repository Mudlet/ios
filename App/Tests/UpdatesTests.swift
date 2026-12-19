import StoreKit
import Testing

@testable import Mudlet

// Where the app says its updates come from, by where StoreKit says the copy came from
struct UpdatesTests {
    @Test func eachSourceIsWhereStoreKitSaysTheCopyCameFrom() {
        #expect(UpdateSource(.production, hasProvisioningProfile: false) == .appStore)
        #expect(UpdateSource(.sandbox, hasProvisioningProfile: false) == .testFlight)
        #expect(UpdateSource(.sandbox, hasProvisioningProfile: true) == .fromSource, "a build Xcode installed")
        #expect(UpdateSource(.xcode, hasProvisioningProfile: true) == .fromSource)
    }

    @Test func itsLinksOpenTestFlightAndTheReleases() {
        #expect(UpdateSource.testFlightApp.scheme == "itms-beta")
        #expect(UpdateSource.releases.absoluteString == "https://github.com/Mudlet/ios/releases")
    }
}
