import StoreKit
import SwiftUI

/// Where this copy's updates come from, as Android's `UpdateCheck` says under the version: a test build from TestFlight,
/// which tells the player of a newer one and installs it; a copy from the App Store, which updates it; or one built
/// from source, which nothing updates. The app asks no server of its own: docs/divergences.md, "A test build does not
/// look for a newer one itself, yet".
struct UpdatesSection: View {
    private enum Known: Equatable {
        case asking
        /// StoreKit could not say in time, as offline with nothing cached: nothing is shown rather than a guess
        case unknown
        case source(UpdateSource)
    }

    @State private var known = Known.asking
    @Environment(\.openURL) private var openURL

    var body: some View {
        if known != .unknown {
            Section {
                switch known {
                case .asking:
                    // A row while StoreKit answers, which carries the task: a List may never show an empty section's
                    ProgressView()
                        .task {
                            known = await UpdateSource.current().map(Known.source) ?? .unknown
                        }
                case .unknown:
                    EmptyView()
                case .source(.testFlight):
                    Text(.updatesTestFlight)
                    Button(.updatesOpenTestFlight) { openURL(UpdateSource.testFlightApp) }
                case .source(.appStore):
                    Text(.updatesAppStore)
                case .source(.fromSource):
                    Text(.updatesFromSource)
                    Button(.updatesOpenReleases) { openURL(UpdateSource.releases) }
                }
            } header: {
                Text(.updatesHeading).sectionHeading()
            }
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
    /// profile, whatever StoreKit says; else StoreKit's word, or nil when StoreKit cannot say within seconds, as
    /// offline with nothing cached, so that nothing wrong is shown
    static func current(within seconds: Double = 5) async -> UpdateSource? {
        #if targetEnvironment(simulator)
            return .fromSource
        #else
            if Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") != nil { return .fromSource }
            // StoreKit may wait on the App Store's servers, as offline or behind a captive portal: no answer in time is
            // none
            return await withCheckedContinuation { continuation in
                // Whichever answers first: a task group would wait for StoreKit even once the time is up
                let answer = FirstAnswer(continuation)
                Task {
                    // An unverified answer still says where the copy came from, which is all this needs
                    let environment = try? await AppTransaction.shared.unsafePayloadValue.environment
                    answer.give(environment.map { UpdateSource($0, hasProvisioningProfile: false) })
                }
                Task {
                    try? await Task.sleep(for: .seconds(seconds))
                    answer.give(nil)
                }
            }
        #endif
    }

    /// Resumes its continuation with the first answer given, and ignores the rest
    private final class FirstAnswer: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<UpdateSource?, Never>?

        init(_ continuation: CheckedContinuation<UpdateSource?, Never>) {
            self.continuation = continuation
        }

        func give(_ answer: UpdateSource?) {
            let waiting = lock.withLock {
                defer { continuation = nil }
                return continuation
            }
            waiting?.resume(returning: answer)
        }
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
