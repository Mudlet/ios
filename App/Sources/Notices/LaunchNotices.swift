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
        (showing != nil && (shownIn == window || !claimed)) || reportUpIn == window
    }

    /// Whether a window has claimed the notice, which it takes with it if it closes
    private var claimed = false

    /// `reportIn` until Report a problem has left the screen, a little after its Close clears that
    private var reportUpIn: UUID?

    /// How many games are connected now, which the run records as the app goes away: the engine's (`follow`)
    @ObservationIgnored var connectedGames: () -> Int = { 0 }

    /// How the last run ended, which a problem report says
    let lastEnding: AppRuns.Ending

    private let runs: AppRuns
    @ObservationIgnored private var away = false

    /// A UI test's run (`-resetForUITests YES`) starts as after a clean ending, as XCTest ends each run the way a
    /// crash does
    init(defaults: UserDefaults) {
        runs = AppRuns(store: defaults, bootedAt: Self.bootedAt)
        lastEnding = runs.started()
        guard !defaults.bool(forKey: "resetForUITests") else { return }
        guard case .endedAway = lastEnding else {
            showing = runs.notice(after: lastEnding)
            return
        }
        // iOS stopping the app away and a crash there end a run alike, but for iOS's report of the crash
        // (`CrashReports`), which comes within moments of the start if at all. What else the start asks does not wait for
        // it, as the notice waits for that to go
        untold = true
        Task { [weak self] in
            try? await Task.sleep(for: Self.reportWait)
            self?.noReportCame()
        }
    }

    /// How long a start after a run that ended away waits for iOS's report of a crash
    static let reportWait = Duration.seconds(2)

    /// Whether the last run ended away and nothing has told the player how yet
    private var untold = false

    /// A notice decided a moment into the start, until nothing is over its window: something else may be up by then,
    /// under which SwiftUI would drop it unshown, and which a notice showing would close (`busy`)
    private(set) var waiting: LaunchNotice?

    /// iOS has reported a crash: the last run's, where that is still to be told
    func crashReported() {
        if untold { waiting = .crashed }
    }

    /// iOS has reported no crash in the time it has for that
    func noReportCame() {
        if untold, waiting == nil { waiting = runs.notice(after: lastEnding) }
    }

    func showWaiting() {
        guard let waiting else { return }
        showing = waiting
        self.waiting = nil
        untold = false
    }

    /// The games that lose their connection if iOS ends the app away are the engine's connected ones, as they are by
    /// then: one may end, or connect again, in the time the app has left
    func follow(_ engine: AppEngine) {
        connectedGames = { [weak engine] in engine?.gamesConnected.count ?? 0 }
        engine.onConnection = { [weak self] in
            guard let self, away else { return }
            runs.moved(front: false, connected: connectedGames())
        }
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
        case .active:
            away = false
            runs.moved(front: true)
        case .background:
            away = true
            runs.moved(front: false, connected: connectedGames())
        // Inactive is the app switcher or a call over the app, which is still on the screen
        default: break
        }
    }

    /// window claims the notice, unless another window has
    func claim(for window: UUID) {
        if shownIn == nil { shownIn = window }
        claimed = true
    }

    /// window goes, and another may claim the notice
    func release(from window: UUID) {
        if shownIn == window { shownIn = nil }
        if reportIn == window { reportIn = nil }
        if reportUpIn == window { reportUpIn = nil }
    }

    func ending() {
        // What the engine tells of the games from here on is no more the run's
        away = false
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
    @State private var cover = CoverProbe()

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
            .coverProbe(cover)
            .task(id: waits) {
                guard waits else { return }
                while cover.covered {
                    guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
                }
                notices.showWaiting()
            }
            .onAppear { notices.claim(for: window) }
            .onDisappear { notices.release(from: window) }
    }

    /// Whether a notice waits to show in this window
    private var waits: Bool { notices.waiting != nil && notices.shownIn == window }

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

    /// What else the view would present waits for this
    @MainActor var busy: Bool { notices.busy(in: window) }
}

extension EnvironmentValues {
    @Entry var launchNotices: LaunchNoticesPlace?
}

/// Holds a view's own questions while the notice is up in its window, and until its alert has left the screen: SwiftUI
/// shows neither of one that goes and one asked for in the same moment
private struct HeldByLaunchNotice: ViewModifier {
    @Binding var held: Bool
    @Environment(\.launchNotices) private var place

    func body(content: Content) -> some View {
        content.task(id: place?.busy == true) {
            if place?.busy == true {
                held = true
            } else if held {
                guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                held = false
            }
        }
    }
}

extension View {
    /// `held` follows the notice a turn after it comes and a second after it goes: a question waits for either
    func heldByLaunchNotice(_ held: Binding<Bool>) -> some View {
        modifier(HeldByLaunchNotice(held: held))
    }

    func launchNotices(_ notices: LaunchNotices) -> some View {
        modifier(LaunchNoticeAlerts(notices: notices))
    }
}
