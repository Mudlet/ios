/// Which "new game text" notifications to show while the app is away, as each game's text comes: the phone's form of
/// desktop Mudlet's taskbar flash, as Android's `GameNotices`. A game asks for the player's attention as desktop would
/// flash (its "Notify on new data", a script's `alert()`, the game's bell); from then until the player comes back its
/// one notice follows its unread count. Read and changed on the main thread, as the engine's calls come.
@MainActor
public final class GameNotices {
    /// Show or update the game's notice; `latest` is its newest line, nil unless the player allows game text on
    /// notifications.
    public struct Show: Sendable, Hashable {
        public var game: String
        public var unread: Int
        public var latest: String?

        public init(game: String, unread: Int, latest: String?) {
            self.game = game
            self.unread = unread
            self.latest = latest
        }
    }

    private var away = false

    // Each game that asked for attention since the app left, and the count its notice shows, nil before the first
    private var noticed: [String: Int?] = [:]

    public init() {}

    /// The app left (`away`) or came back: coming back returns every game whose notice is to go, and each leaving
    /// starts afresh. Told again what it already is changes nothing, so the notices shown while away are still known.
    public func appState(away: Bool) -> Set<String> {
        guard away != self.away else { return [] }
        self.away = away
        let shown = Set(noticed.filter { $0.value != nil }.keys)
        noticed.removeAll()
        return away ? [] : shown
    }

    /// The game has `unread` lines the player has not seen, the newest `latest`; `attention` when it asks for the
    /// player. `withText`: the player allows game text on notifications (`AppSetting.gameTextInNotifications`).
    public func text(game: String, unread: Int, latest: String, attention: Bool, withText: Bool) -> Show? {
        guard away else { return nil }
        if attention && noticed[game] == nil {
            noticed[game] = .some(nil)
        }
        guard let shown = noticed[game], shown != unread else { return nil }
        noticed[game] = unread
        let text = withText && !latest.allSatisfy(\.isWhitespace) ? latest : nil
        return Show(game: game, unread: unread, latest: text)
    }

    /// The game closed: returns whether it had a notice, which goes with it.
    public func closed(_ game: String) -> Bool {
        noticed.removeValue(forKey: game).map { $0 != nil } ?? false
    }
}

/// The names the app's notifications go by, which are stored names: iOS keeps the categories' settings, and a
/// delivered notification's identifiers, across versions. The categories are Android's channels' ids.
public enum GameNotificationNames {
    /// A script's showNotification(), as Android's "tells" channel
    public static let tellsCategory = "tells"
    /// A game's unread lines while the app is away, as Android's "newText" channel
    public static let newTextCategory = "newText"
    /// The warning that iOS is about to pause the app, which Android, with its foreground service, has no need of
    public static let awayCategory = "away"
    /// The key of a notification's `userInfo` naming the game its tap brings to the front
    public static let profileKey = "profile"
    /// The key of a tell's `userInfo` holding when it goes, in seconds since 1970, which outlives the app
    public static let expiresKey = "expires"
    /// `UserDefaults` key, Android's preference of the name: true once the player turned down being asked, with Not now
    public static let declinedKey = "notificationsDeclined"

    /// The one "new game text" notification of a game, replaced as its count changes
    public static func newTextIdentifier(_ game: String) -> String {
        "\(newTextCategory).\(game)"
    }
}

/// What posts the app's notifications; the app implements it, and tests record it.
@MainActor
public protocol GameNotificationPosting: AnyObject {
    /// A tell: a script's `showNotification()` from `game` (empty for the engine's own). It goes after `expireMs`, if
    /// one was given.
    func postTell(game: String, title: String, text: String, expireMs: Int)
    /// Shows or updates a game's "new game text" notification
    func show(_ show: GameNotices.Show)
    /// Takes away these games' "new game text" notifications
    func cancelNewText(_ games: [String])
}

/// The open games' text and calls for attention reaching the "new game text" notifications, as Android's engine tells
/// its `EngineNotifications` of them: `GameNotices` decides, from what `OpenGames` counts, while the app is away.
@MainActor
public final class GameAlerts {
    private let games: OpenGames
    private let notices = GameNotices()
    private let poster: any GameNotificationPosting
    private let withText: () -> Bool

    /// withText: whether the player allows game text on notifications, read as each notice is made. games holds it only
    /// weakly, so its owner keeps it for as long as the notices are to follow the games.
    public init(games: OpenGames, poster: any GameNotificationPosting, withText: @escaping () -> Bool) {
        self.games = games
        self.poster = poster
        self.withText = withText
        precondition(games.alerts == nil, "one GameAlerts to a game list: a second would take the first's place")
        // From the app's state as it starts, which may be the background; nothing is shown yet to take away
        _ = notices.appState(away: !games.appActive)
        games.alerts = self
    }

    /// The app came to the front (`active`) or left it; coming back takes every notice away.
    public func appState(active: Bool) {
        games.appActive = active
        let gone = notices.appState(away: !active)
        if !gone.isEmpty { poster.cancelNewText(gone.sorted()) }
    }

    /// The game closed: its notice goes with it.
    public func closed(_ game: String) {
        if notices.closed(game) { poster.cancelNewText([game]) }
    }

    func waiting(_ game: OpenGame, latest: String) {
        guard
            let show = notices.text(
                game: game.name, unread: game.unread, latest: latest, attention: game.attention,
                withText: withText())
        else { return }
        poster.show(show)
    }
}
