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
            Text(.updatesHeading)
        }
        .task {
            source = await UpdateSource.current()
        }
    }
}

/// Where a copy of the app came from, which is what updates it.
enum UpdateSource: Equatable {
    case testFlight, appStore, fromSource

    /// StoreKit's word for where the app came from: TestFlight's builds are its sandbox. Nil, as for a copy StoreKit
    /// knows nothing of, is one built from source.
    init(_ environment: AppStore.Environment?) {
        switch environment {
        case .production?: self = .appStore
        case .sandbox?: self = .testFlight
        default: self = .fromSource
        }
    }

    static func current() async -> UpdateSource {
        // An unverified answer still says where the copy came from, which is all this needs
        let environment = try? await AppTransaction.shared.unsafePayloadValue.environment
        return UpdateSource(environment)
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
