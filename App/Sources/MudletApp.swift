import MudletCore
import OSLog
import SwiftUI

@main
struct MudletApp: App {
    @Environment(\.scenePhase) private var scenePhase
    // The app's, not a view's, and one for every window: SwiftUI may make a view again, and Qt allows one engine in a
    // process
    @State private var engine: AppEngine
    @State private var background: BackgroundSession

    init() {
        #if DEBUG
            let engineFolder = Self.resetForUITests()
            PadConditions.setKeyboardForUITests()
            GameNotifications.shared.takeTapsForUITests()
            // XCTest waits for the app to be still before each step, which every sheet's and push's animation delays
            if UserDefaults.standard.bool(forKey: "resetForUITests") {
                UIView.setAnimationsEnabled(true)
            }
        #else
            let engineFolder = ""
        #endif
        // Once a launch, before any window makes the engine; every window of an iPad makes a RootView
        AppBackup.atStart()
        AppFiles.clearStaging()
        // Last: whatever changes the engine's files as the app starts must run before the engine reads them here
        let engine = AppEngine.make(configDir: engineFolder)
        _engine = State(initialValue: engine)
        let background = BackgroundSession(engine: engine.control)
        background.alerts = engine.alerts
        background.notifications = GameNotifications.shared
        background.warn = { GameNotifications.shared.warnOfSuspension($0) }
        // A save may replace a file that was marked, and the time running out saves long after the phase changed
        background.saved = { AppBackup.markExcluded() }
        background.follow(engine)
        _background = State(initialValue: background)
        #if DEBUG
            let port = UserDefaults.standard.integer(forKey: "walkPort")
            if port > 0 {
                Task { @MainActor in
                    while !engine.running { try? await Task.sleep(for: .milliseconds(200)) }
                    try? engine.save(Profile(name: "Evening", host: "127.0.0.1", port: port), password: nil)
                    let second = UserDefaults.standard.integer(forKey: "walkPort2")
                    if second > 0 { try? engine.save(Profile(name: "Morning", host: "127.0.0.1", port: second), password: nil) }
                }
            }
        #endif
    }

    #if DEBUG
        /// The UI tests start each test from a new install's state, which XCUIApplication cannot give: for the engine,
        /// a folder of its own emptied, as its own files hold the profiles and the session it would restore from the
        /// test before. A test's relaunch (`-keepUITestEngine YES`, `UITestCase.relaunchKeepingState`) takes that
        /// folder as it is, as the app's own would hold none of what the test made. Returns that folder, or "" for the
        /// app's own outside the UI tests.
        private static func resetForUITests() -> String {
            let folder = FileManager.default.temporaryDirectory.appending(
                path: "UITestEngine", directoryHint: .isDirectory)
            if UserDefaults.standard.bool(forKey: "keepUITestEngine") {
                return folder.path(percentEncoded: false)
            }
            guard UserDefaults.standard.bool(forKey: "resetForUITests"), let domain = Bundle.main.bundleIdentifier
            else { return "" }
            UserDefaults.standard.removePersistentDomain(forName: domain)
            if !PasswordStore(items: KeychainSecrets()).forgetAll() {
                log.error("The UI tests' reset could not forget the Keychain's passwords")
            }
            for removed in [CommandSuggestions.folder, ConsoleFonts.folder, folder] {
                do {
                    try FileManager.default.removeItem(at: removed)
                } catch CocoaError.fileNoSuchFile {
                    // A first run's, which has none to remove
                } catch {
                    let path = removed.path(percentEncoded: false)
                    log.error("The UI tests' reset could not remove \(path, privacy: .public): \(error)")
                }
            }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch {
                let path = folder.path(percentEncoded: false)
                // Not "", the app's own folder: the tests would run on what an earlier test left there
                fatalError("The UI tests' reset could not make \(path): \(error)")
            }
            return folder.path(percentEncoded: false)
        }

        private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "MudletApp")
    #endif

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
            .launchNotices(LaunchNotices.shared)
            // Not in init, which iOS runs too as it readies an app nobody has opened: that is no run to record
            .onAppear {
                LaunchNotices.shared.follow(engine)
                CrashReports.shared.follow()
            }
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
