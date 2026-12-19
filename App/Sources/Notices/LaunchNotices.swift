import MudletCore
import SwiftUI
import UIKit

/// The notice the app shows as it starts, about how its last run ended (`AppRuns`): that iOS stopped Mudlet away from
/// the screen with games connected, as Android's `EngineStoppedExplanation`, or that it crashed, with an offer to
/// report it, as Android's `CrashReportOffer`. Each run records where it is as the scene moves (`moved(to:)`) and as
/// iOS ends it (`ending()`).
@MainActor @Observable
final class LaunchNotices {
    static let shared = LaunchNotices(defaults: .standard)

    /// The notice showing, or nil
    private(set) var showing: LaunchNotice?

    /// How many games are connected now, which the run records as the app goes away: the game screen sets it, and
    /// until it does none are
    @ObservationIgnored var connectedGames: () -> Int = { 0 }

    private let runs: AppRuns

    /// A UI test's run (`-resetForUITests YES`) starts as after a clean ending, as XCTest ends each run the way a
    /// crash does
    init(defaults: UserDefaults) {
        runs = AppRuns(store: defaults, bootedAt: Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime)
        let ending = runs.started()
        showing = defaults.bool(forKey: "resetForUITests") ? nil : runs.notice(after: ending)
    }

    func moved(to phase: ScenePhase) {
        switch phase {
        case .active: runs.moved(front: true)
        case .background: runs.moved(front: false, connected: connectedGames())
        // Inactive is the app switcher or a call over the app, which is still on the screen
        default: break
        }
    }

    func ending() {
        runs.ending()
    }

    /// The player answered notice: the one about iOS stopping Mudlet never shows again, as on Android.
    func answer(_ notice: LaunchNotice) {
        if notice == .endedAway { runs.stoppedAnswered = true }
        if showing == notice { showing = nil }
    }

    /// A new issue on the app's GitHub about a crash, with the versions in it: GitHub shows the player all of it
    /// before anything is sent.
    static func crashIssue(app: String, build: String, system: String, device: String) -> URL? {
        let body = """
            **What happened**
            Mudlet crashed.

            **What you were doing**


            **Versions**
            Mudlet \(app) (\(build)), iOS \(system), \(device)
            """
        var address = URLComponents(string: issuesUrl)
        address?.queryItems = [URLQueryItem(name: "title", value: "Crash"), URLQueryItem(name: "body", value: body)]
        return address?.url
    }

    static func crashIssueForThisDevice() -> URL? {
        let info = Bundle.main.infoDictionary
        return crashIssue(
            app: info?["CFBundleShortVersionString"] as? String ?? "?",
            build: info?["CFBundleVersion"] as? String ?? "?",
            system: UIDevice.current.systemVersion, device: UIDevice.current.model)
    }
}

/// The launch notices' alerts over the app's first screen.
struct LaunchNoticeAlerts: ViewModifier {
    let notices: LaunchNotices
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            .alert(Text(.engineEndedTitle), isPresented: shown(.endedAway)) {
                Button {
                    notices.answer(.endedAway)
                } label: {
                    Text(.engineEndedOk)
                }
            } message: {
                Text(.engineEndedMessage)
            }
            .alert(Text(.crashOfferTitle), isPresented: shown(.crashed)) {
                Button {
                    notices.answer(.crashed)
                    if let issue = LaunchNotices.crashIssueForThisDevice() { openURL(issue) }
                } label: {
                    Text(.crashOfferReport)
                }
                Button(role: .cancel) {
                    notices.answer(.crashed)
                } label: {
                    Text(.crashOfferNotNow)
                }
            } message: {
                Text(.crashOfferMessage)
            }
    }

    private func shown(_ notice: LaunchNotice) -> Binding<Bool> {
        Binding(
            get: { notices.showing == notice },
            // Each button answers for itself; this only follows the alert as it goes
            set: { _ in })
    }
}

extension View {
    func launchNotices(_ notices: LaunchNotices) -> some View {
        modifier(LaunchNoticeAlerts(notices: notices))
    }
}
