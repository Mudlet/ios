import MudletCore
import SwiftUI
import UserNotifications

/// The app's notifications, as Android's `EngineNotifications`: a script's `showNotification()` as a tell, filed under
/// its game, and each game's "new game text" while the app is away, which `GameNotices` decides. A tap brings the game
/// it is about to the front, through `opened`.
@MainActor
final class GameNotifications: NSObject {
    static let shared = GameNotifications()

    /// The game a tapped notification is about, for the game screen to bring to the front. A tap that launched the
    /// app comes before any screen has set it, so it waits here until one does.
    var opened: ((String) -> Void)? {
        didSet {
            if let opened, let game = tappedBeforeOpened {
                tappedBeforeOpened = nil
                opened(game)
            }
        }
    }
    private var tappedBeforeOpened: String?

    /// Whether the app is in front: a tell then makes no sound, as Android's is silent there. Coming back takes away
    /// the tells whose time ran out while the app was suspended or ended, when nothing of it ran to take them.
    var appActive = true {
        didSet { if appActive { removeExpiredTells() } }
    }

    /// The player tapped a notification about `game`.
    func tapped(_ game: String) {
        if let opened {
            opened(game)
        } else {
            tappedBeforeOpened = game
        }
    }

    private var center: UNUserNotificationCenter { .current() }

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
        ])
        removeExpiredTells()
    }

    /// Asks the player once whether the app may notify them, as the first game opens; an answer they gave stands.
    func askIfNotAsked() async {
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// A script's `showNotification()` from `game`, which goes after `expireMs` if it gave one.
    func postTell(game: String, title: String, text: String, expireMs: Int) {
        let identifier = "\(GameNotificationNames.tellsCategory).\(UUID().uuidString)"
        let expires = expireMs > 0 ? Date().addingTimeInterval(Double(expireMs) / 1000) : nil
        let content = Self.tell(game: game, title: title, text: text, expires: expires)
        center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
        guard expires != nil else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(expireMs))
            Self.remove([identifier], from: center)
        }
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
                trigger: nil))
    }

    /// Takes away the "new game text" notifications of these games.
    func cancelNewText(_ games: some Collection<String>) {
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
        if category == GameNotificationNames.tellsCategory {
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

/// The app's delegate, for what iOS hands it before the first scene: the notifications' delegate.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        GameNotifications.shared.start()
        return true
    }
}
