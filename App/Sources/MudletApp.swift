import MudletCore
import SwiftUI

@main
struct MudletApp: App {
    @Environment(\.scenePhase) private var scenePhase
    // One engine for every window, as the engine is the app's: Qt runs once in a process
    @State private var engine: AppEngine
    @State private var background: BackgroundSession

    init() {
        #if DEBUG
            // The UI tests start each test from a new install's state, which XCUIApplication cannot give
            if UserDefaults.standard.bool(forKey: "resetForUITests"),
                let domain = Bundle.main.bundleIdentifier
            {
                UserDefaults.standard.removePersistentDomain(forName: domain)
                PasswordStore(items: KeychainSecrets()).forgetAll()
                try? FileManager.default.removeItem(at: CommandSuggestions.folder)
            }
        #endif
        // Once a launch, before any window makes the engine; every window of an iPad makes a RootView
        AppBackup.atStart()
        AppFiles.clearStaging()
        // Last: whatever changes the engine's files as the app starts must run before the engine reads them here
        let engine = AppEngine.make()
        _engine = State(initialValue: engine)
        let background = BackgroundSession(engine: engine.control)
        background.alerts = engine.alerts
        background.notifications = GameNotifications.shared
        background.warn = { GameNotifications.shared.warnOfSuspension($0) }
        // A save may replace a file that was marked, and the time running out saves long after the phase changed
        background.saved = { AppBackup.markExcluded() }
        engine.onGamesOnline = { background.connectionsChanged($0) }
        _background = State(initialValue: background)
    }

    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                    if let name = UITestScreens.requested {
                        UITestScreens.Host(name: name)
                    } else if let gallery = UserDefaults.standard.string(forKey: "noticesGallery") {
                        NoticesGallery(kind: gallery)
                    } else {
                        RootView(engine: engine)
                    }
                #else
                    RootView(engine: engine)
                #endif
            }
            // A notice asks something more urgent of the player, and a callout under it could not show
            .environment(\.calloutsHeld, LaunchNotices.shared.showing != nil)
            .launchNotices(LaunchNotices.shared)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                LaunchNotices.shared.ending()
            }
        }
        .commands { GameCommands() }
        .onChange(of: scenePhase) { _, phase in
            LaunchNotices.shared.moved(to: phase)
            background.phaseChanged(to: phase)
            // The app's phase, once for all its windows. Inactive too: under the app switcher it can be swiped away
            // without reaching the background. The suggestions mark their own files as they save them, and the log
            // and credential folders keep theirs; the engine's saves away from the screen mark again as they end.
            if phase != .active { AppBackup.markExcluded() }
        }
    }
}
