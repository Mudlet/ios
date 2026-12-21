import MudletCore
import SwiftUI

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

    /// The window whose player asked to report the crash, which opens Report a problem, as Android's `reportsAsked`
    private(set) var reportIn: UUID?

    /// Whether the notice, or Report a problem opened from it, is up in window. What else it asks as the app starts waits
    /// for that: iOS presents one thing at a time, and SwiftUI drops the other unshown, as the report was dropped for the
    /// notifications' explanation. A notice no window has claimed yet is up in each: the first is about to
    func busy(in window: UUID) -> Bool {
        (showing != nil && (shownIn ?? window) == window) || reportUpIn == window
    }

    /// `reportIn` until Report a problem has left the screen, a little after its Close clears that
    private var reportUpIn: UUID?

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
        if reportIn == window { reportIn = nil }
        if reportUpIn == window { reportUpIn = nil }
    }

    func ending() {
        runs.ending()
    }

    /// The player answered notice: the one about iOS stopping Mudlet never shows again, as on Android.
    func answer(_ notice: LaunchNotice) {
        if notice == .endedAway { runs.stoppedAnswered = true }
        if showing == notice { showing = nil }
    }

    /// The player answered the crash's offer with Report, in window
    func report(in window: UUID) {
        reportUpIn = window
        answer(.crashed)
        reportIn = window
    }

    func reportClosed() {
        reportIn = nil
    }

    /// Report a problem has left the screen
    func reportGone() {
        reportUpIn = nil
    }
}

/// The launch notices' alerts over the app's first screen.
struct LaunchNoticeAlerts: ViewModifier {
    let notices: LaunchNotices
    @State private var window = UUID()

    func body(content: Content) -> some View {
        content
            // A notice asks something more urgent of the player, and a callout under it could not show, nor under the
            // report in its window
            .environment(\.calloutsHeld, notices.showing != nil || notices.busy(in: window))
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
                    notices.report(in: window)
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
            .environment(\.launchNotices, LaunchNoticesPlace(notices: notices, window: window))
            .onAppear { notices.claim(for: window) }
            // The window that showed the notice went with it unanswered
            .onChange(of: notices.shownIn) { _, now in
                if now == nil { notices.claim(for: window) }
            }
            .onDisappear { notices.release(from: window) }
    }

    private func shown(_ notice: LaunchNotice) -> Binding<Bool> {
        Binding(
            get: { notices.showing == notice && notices.shownIn == window },
            // Each button answers for itself; this only follows the alert as it goes
            set: { _ in })
    }
}

/// The launch notices and the window a view is in, so what a notice's answer opens shows in that window
struct LaunchNoticesPlace {
    let notices: LaunchNotices
    let window: UUID
}

extension EnvironmentValues {
    @Entry var launchNotices: LaunchNoticesPlace?
}

extension View {
    func launchNotices(_ notices: LaunchNotices) -> some View {
        modifier(LaunchNoticeAlerts(notices: notices))
    }
}
