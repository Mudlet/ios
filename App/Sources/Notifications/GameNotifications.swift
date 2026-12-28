import MudletCore
import OSLog
import SwiftUI
import UserNotifications

/// The app's notifications, as Android's `EngineNotifications`: a script's `showNotification()` as a tell, filed under
/// its game, and each game's "new game text" while the app is away, which `GameAlerts` gives it. A tap brings the game
/// it is about to the front, through `opened`.
@MainActor
final class GameNotifications: NSObject, GameNotificationPosting {
    static let shared = GameNotifications()

    /// The game a tapped notification is about, for `RootView` to bring to the front; returns whether the game is open.
    /// A tap that launched the app comes before `RootView` has set this and before the engine has reopened its game,
    /// so it waits, tried again in `gamesChanged()`, until the app goes to the background or another tap takes its
    /// place.
    var opened: ((String) -> Bool)? {
        didSet { gamesChanged() }
    }
    private var tappedBeforeOpened: String?

    /// The open games changed: a tap waiting for its game to open goes to it now if it has.
    func gamesChanged() {
        guard let game = tappedBeforeOpened, let opened, opened(game) else { return }
        tappedBeforeOpened = nil
    }

    /// A game shows: returns whether a tap was waiting for it. One waiting for another goes if the player went to this
    /// one, who is not to be taken from it later.
    func shown(_ game: String, byPlayer: Bool) -> Bool {
        let waited = tappedBeforeOpened?.caseInsensitiveCompare(game) == .orderedSame
        if waited || byPlayer { tappedBeforeOpened = nil }
        return waited
    }

    /// Whether the app is in front: a tell then makes no sound, as Android's is silent there. Coming back takes away
    /// the tells whose time ran out while the app was suspended or ended, when nothing of it ran to take them.
    var appActive = true {
        didSet { if appActive { removeExpiredTells() } }
    }

    /// The app went to the background: a tap still waiting for its game goes, not to bring the game to the front long
    /// after, as the player opens it themselves. Not as it is only inactive, as it is on its way to the front at
    /// launch.
    func leftForTheBackground() {
        guard let game = tappedBeforeOpened else { return }
        tappedBeforeOpened = nil
        Self.log.notice("A tapped notification's game did not open: \(game, privacy: .private)")
    }

    /// The player tapped a notification about `game`.
    func tapped(_ game: String) {
        if opened?(game) == true {
            tappedBeforeOpened = nil
            return
        }
        tappedBeforeOpened = game
        Self.log.notice("A tapped notification waits for its game to open: \(game, privacy: .private)")
    }

    #if DEBUG
        /// The name of the Darwin notification by which a UI test taps a notification about the game that the launch
        /// argument `-notifiedGame` names: a real one needs iOS to have been asked first, once for every test
        nonisolated static let tapForUITests = "org.mudlet.mudlet.uitests.tap"

        func takeTapsForUITests() {
            guard UserDefaults.standard.string(forKey: "notifiedGame") != nil else { return }
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(), nil,
                { _, _, _, _, _ in
                    Task { @MainActor in
                        guard let game = UserDefaults.standard.string(forKey: "notifiedGame") else { return }
                        GameNotifications.shared.tapped(game)
                    }
                }, Self.tapForUITests as CFString, nil, .deliverImmediately)
        }
    #endif

    private var center: UNUserNotificationCenter { .current() }
    private nonisolated static let log = Logger(subsystem: "org.mudlet.mudlet", category: "Notifications")

    // UNUserNotificationCenter drops a request without a word otherwise; one the player did not allow is logged as
    // info, not an error, as it is their choice
    private nonisolated static func added(_ error: (any Error)?) {
        guard let error else { return }
        if (error as? UNError)?.code == .notificationsNotAllowed {
            log.info("A notification was not posted: the player has not allowed them")
        } else {
            log.error("A notification was not posted: \(String(describing: error), privacy: .public)")
        }
    }

    /// Must run before the app finishes launching, so a tap that launches the app reaches `opened`.
    func start() {
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: GameNotificationNames.tellsCategory, actions: [], intentIdentifiers: [],
                hiddenPreviewsBodyPlaceholder: String(localized: .notificationsHiddenTell), options: []),
            UNNotificationCategory(
                identifier: GameNotificationNames.newTextCategory, actions: [], intentIdentifiers: [],
                hiddenPreviewsBodyPlaceholder: String(localized: .notificationsHiddenNewText), options: []),
            UNNotificationCategory(
                identifier: GameNotificationNames.awayCategory, actions: [], intentIdentifiers: [],
                hiddenPreviewsBodyPlaceholder: String(localized: .notificationsHiddenAway), options: []),
        ])
        removeExpiredTells()
    }

    /// Whether to explain why the app would notify before iOS asks, as Android does: iOS has not asked yet, and the
    /// player has not turned it down. iOS asks only once, so there is no asking again after a refusal, as Android may.
    func shouldExplain(_ defaults: UserDefaults = .standard) async -> Bool {
        guard !defaults.bool(forKey: GameNotificationNames.declinedKey) else { return false }
        return await center.notificationSettings().authorizationStatus == .notDetermined
    }

    /// The player turned down being asked: the explanation is not shown again on this device. A new phone, whose iOS has
    /// not asked either, shows it once more (`BackupScope`).
    func decline(_ defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: GameNotificationNames.declinedKey)
    }

    /// Asks the player whether the app may notify them; an answer they gave stands. Should iOS fail to ask, the
    /// explanation shows again at the next launch, as neither iOS nor the player has answered.
    func askIfNotAsked() async {
        guard await center.notificationSettings().authorizationStatus == .notDetermined else {
            Self.log.info("Notifications not asked for: iOS already has the player's answer")
            return
        }
        do {
            let allowed = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            Self.log.info("Notifications allowed: \(allowed, privacy: .public)")
        } catch {
            Self.log.error("Notifications could not be asked for: \(String(describing: error), privacy: .public)")
        }
    }

    /// A script's `showNotification()` from `game`, empty for the engine's own; it goes after `expireMs`, if one was
    /// given.
    func postTell(game: String, title: String, text: String, expireMs: Int) {
        let identifier = "\(GameNotificationNames.tellsCategory).\(UUID().uuidString)"
        let expires = expireMs > 0 ? Date().addingTimeInterval(Double(expireMs) / 1000) : nil
        let content = Self.tell(game: game, title: title, text: text, expires: expires)
        center.add(
            UNNotificationRequest(identifier: identifier, content: content, trigger: nil),
            withCompletionHandler: Self.added)
        guard expires != nil else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(expireMs))
            Self.remove([identifier], from: center)
        }
    }

    /// Tells the player that these games may lose their connection, as iOS is about to suspend the app
    func warnOfSuspension(_ games: [String]) {
        center.add(
            UNNotificationRequest(
                identifier: "\(GameNotificationNames.awayCategory).\(UUID().uuidString)",
                content: Self.suspensionWarning(games, at: Date()), trigger: nil),
            withCompletionHandler: Self.added)
    }

    // The deadline is in the tell itself, as iOS ends a suspended app without a word and keeps what it delivered
    private func removeExpiredTells() {
        center.getDeliveredNotifications { delivered in
            Self.remove(
                Self.expiredTells(delivered.map(\.request), at: Date()), from: UNUserNotificationCenter.current())
        }
    }

    nonisolated static func expiredTells(_ requests: [UNNotificationRequest], at now: Date) -> [String] {
        requests.filter { request in
            guard let expires = request.content.userInfo[GameNotificationNames.expiresKey] as? Double else {
                return false
            }
            return expires <= now.timeIntervalSince1970
        }.map(\.identifier)
    }

    // A request iOS has not delivered yet is pending, and removing only the delivered ones leaves it to arrive after
    nonisolated static func remove(_ identifiers: [String], from center: some NotificationRemoving) {
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    /// Shows or updates a game's "new game text" notification.
    func show(_ show: GameNotices.Show) {
        center.add(
            UNNotificationRequest(
                identifier: GameNotificationNames.newTextIdentifier(show.game), content: Self.newText(show),
                trigger: nil), withCompletionHandler: Self.added)
    }

    /// Takes away the "new game text" notifications of these games.
    func cancelNewText(_ games: [String]) {
        Self.remove(games.map(GameNotificationNames.newTextIdentifier), from: center)
    }

    static func tell(game: String, title: String, text: String, expires: Date? = nil) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = text
        content.categoryIdentifier = GameNotificationNames.tellsCategory
        content.sound = .default
        if !game.isEmpty {
            content.subtitle = game
            content.threadIdentifier = game
            content.userInfo[GameNotificationNames.profileKey] = game
        }
        if let expires {
            content.userInfo[GameNotificationNames.expiresKey] = expires.timeIntervalSince1970
        }
        return content
    }

    /// As the engine's own tell, under no game, as it is about all of them, in a category of its own for what a locked
    /// screen hiding previews shows. It expires as it is posted, so the app takes it away as it is next in front, when
    /// it no longer holds, also after iOS ended the app.
    static func suspensionWarning(_ games: [String], at now: Date) -> UNMutableNotificationContent {
        let content = tell(
            game: "", title: String(localized: .notificationsSuspensionTitle),
            text: String(localized: .notificationsSuspensionText(games.formatted(.list(type: .and)))), expires: now)
        content.categoryIdentifier = GameNotificationNames.awayCategory
        return content
    }

    /// The game's name over its newest line, with the count under it; or the count alone, which is also all a locked
    /// screen hiding previews shows, never the game's text.
    static func newText(_ show: GameNotices.Show) -> UNMutableNotificationContent {
        newText(game: show.game, unread: show.unread, latest: show.latest)
    }

    static func newText(game: String, unread: Int, latest: String?) -> UNMutableNotificationContent {
        let count =
            unread > 0
            ? String(localized: .notificationsUnread(unread)) : String(localized: .notificationsAttention)
        let content = UNMutableNotificationContent()
        content.title = game
        if let latest {
            content.body = latest
            content.subtitle = count
        } else {
            content.body = count
        }
        content.categoryIdentifier = GameNotificationNames.newTextCategory
        content.threadIdentifier = game
        content.userInfo = [GameNotificationNames.profileKey: game]
        // Desktop Mudlet only flashes its taskbar, so this asks for no sound, as Android's channel is low
        content.interruptionLevel = .passive
        return content
    }
}

extension GameNotifications: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let category = notification.request.content.categoryIdentifier
        let active = await MainActor.run { appActive }
        return Self.presentation(category: category, active: active)
    }

    /// How a notification shows while the app is in the foreground, which includes inactive, with Notification Center
    /// or a call over it.
    nonisolated static func presentation(category: String, active: Bool) -> UNNotificationPresentationOptions {
        if category == GameNotificationNames.tellsCategory || category == GameNotificationNames.awayCategory {
            return active ? [.banner, .list] : [.banner, .list, .sound]
        }
        // A game's new text is for while the player is away; while active, the game screen shows it. Passive, it goes
        // to the list alone, as it would with the app in the background.
        return active ? [] : [.list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard let game = response.notification.request.content.userInfo[GameNotificationNames.profileKey] as? String
        else { return }
        await MainActor.run { tapped(game) }
    }
}

/// What removes notifications: `UNUserNotificationCenter`, or a test's record of what was removed.
protocol NotificationRemoving {
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
}

extension UNUserNotificationCenter: NotificationRemoving {}

/// The app's delegate, for what iOS hands it before the first scene: the notifications' delegate. A responder, for the
/// menu bar to ask it.
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        GameNotifications.shared.start()
        return true
    }

    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        // Nothing of the app's is in it, and an iPad's menu bar shows it empty
        if builder.system == .main { builder.remove(menu: .view) }
    }
}
