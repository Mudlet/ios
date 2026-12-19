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

    /// The window that shows it: on an iPad each of the app's windows has the alerts, and one shows the notice
    private(set) var shownIn: UUID?

    /// How many games are connected now, which the run records as the app goes away: the game screen sets it, and
    /// until it does none are
    @ObservationIgnored var connectedGames: () -> Int = { 0 }

    private let runs: AppRuns

    /// A UI test's run (`-resetForUITests YES`) starts as after a clean ending, as XCTest ends each run the way a
    /// crash does
    init(defaults: UserDefaults) {
        runs = AppRuns(store: defaults, bootedAt: Self.bootedAt)
        let ending = runs.started()
        showing = defaults.bool(forKey: "resetForUITests") ? nil : runs.notice(after: ending)
    }

    /// When the device last started, in seconds since 1970: the kernel's boot time, as the uptime ProcessInfo gives
    /// stops while the device sleeps, which would move a boot time made from it by each sleep
    static var bootedAt: TimeInterval {
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        var booted = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctl(&mib, u_int(mib.count), &booted, &size, nil, 0) == 0 else {
            return Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime
        }
        return TimeInterval(booted.tv_sec) + TimeInterval(booted.tv_usec) / 1_000_000
    }

    func moved(to phase: ScenePhase) {
        switch phase {
        case .active: runs.moved(front: true)
        case .background: runs.moved(front: false, connected: connectedGames())
        // Inactive is the app switcher or a call over the app, which is still on the screen
        default: break
        }
    }

    /// window claims the notice, unless another window has
    func claim(for window: UUID) {
        if shownIn == nil { shownIn = window }
    }

    /// window goes, and another may claim the notice
    func release(from window: UUID) {
        if shownIn == window { shownIn = nil }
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
    @State private var window = UUID()

    func body(content: Content) -> some View {
        content
            .alert(Text(.engineEndedTitle), isPresented: shown(.endedAway)) {
                // Its one button, which Escape answers too
                Button(role: .cancel) {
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
                .keyboardShortcut(.defaultAction)
                Button(role: .cancel) {
                    notices.answer(.crashed)
                } label: {
                    Text(.crashOfferNotNow)
                }
            } message: {
                Text(.crashOfferMessage)
            }
            .onAppear { notices.claim(for: window) }
            .onDisappear { notices.release(from: window) }
    }

    private func shown(_ notice: LaunchNotice) -> Binding<Bool> {
        Binding(
            get: { notices.showing == notice && notices.shownIn == window },
            // Each button answers for itself; this only follows the alert as it goes
            set: { _ in })
    }
}

extension View {
    func launchNotices(_ notices: LaunchNotices) -> some View {
        modifier(LaunchNoticeAlerts(notices: notices))
    }
}
