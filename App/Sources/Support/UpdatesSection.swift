import StoreKit
import SwiftUI

/// Where this copy's updates come from, as Android's `UpdateCheck` says under the version: a test build from TestFlight,
/// which tells the player of a newer one and installs it; a copy from the App Store, which updates it; or one built
/// from source, which nothing updates. The app asks no server of its own: docs/divergences.md, "A test build does not
/// look for a newer one itself, yet".
struct UpdatesSection: View {
    /// nil until StoreKit says where the app came from
    @State private var source: UpdateSource?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            switch source {
            case nil:
                EmptyView()
            case .testFlight?:
                Text(.updatesTestFlight)
                Button(.updatesOpenTestFlight) { openURL(UpdateSource.testFlightApp) }
            case .appStore?:
                Text(.updatesAppStore)
            case .fromSource?:
                Text(.updatesFromSource)
                Button(.updatesOpenReleases) { openURL(UpdateSource.releases) }
            }
        } header: {
            // No heading over nothing while StoreKit has not said; the section stays, so its task runs
            if source != nil {
                Text(.updatesHeading)
            }
        }
        .task {
            source = await UpdateSource.current()
        }
    }
}

/// Where a copy of the app came from, which is what updates it.
enum UpdateSource: Equatable {
    case testFlight, appStore, fromSource

    /// StoreKit's word for where the app came from. TestFlight's builds are its sandbox, but so is a copy built from
    /// source and installed from Xcode, which, unlike TestFlight's and the App Store's, carries a provisioning profile.
    /// `.xcode`, StoreKit's own testing, is a copy built from source.
    init(_ environment: AppStore.Environment, hasProvisioningProfile: Bool) {
        switch environment {
        case .production: self = .appStore
        case .sandbox: self = hasProvisioningProfile ? .fromSource : .testFlight
        default: self = .fromSource
        }
    }

    /// Where this copy came from: from source wherever it was built for the Simulator or carries a provisioning
    /// profile, whatever StoreKit says; else StoreKit's word, or nil when StoreKit cannot say now, as offline with
    /// nothing cached, so that nothing wrong is shown
    static func current() async -> UpdateSource? {
        #if targetEnvironment(simulator)
            return .fromSource
        #else
            if Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") != nil { return .fromSource }
            // An unverified answer still says where the copy came from, which is all this needs
            guard let environment = try? await AppTransaction.shared.unsafePayloadValue.environment else { return nil }
            return UpdateSource(environment, hasProvisioningProfile: false)
        #endif
    }

    // Constants written here, which a typo would break at once in UpdatesTests
    // swift-format-ignore: NeverForceUnwrap
    static let testFlightApp = URL(string: "itms-beta://")!
    // swift-format-ignore: NeverForceUnwrap
    static let releases = URL(string: "https://github.com/Mudlet/ios/releases")!
}

#Preview {
    NavigationStack {
        List {
            UpdatesSection()
        }
    }
}
