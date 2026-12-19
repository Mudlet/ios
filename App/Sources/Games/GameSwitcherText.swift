import Foundation
import MudletCore

extension ConnectionState {
    /// The state in words, as the switcher shows it and VoiceOver reads it (Android's `ConnectionState.text()`)
    var words: String {
        switch self {
        case .noEngine: String(localized: .connectionNoEngine)
        case .disconnected: String(localized: .connectionDisconnected)
        case .connecting(target: nil): String(localized: .connectionConnecting)
        case .connecting(target: let target?): String(localized: .connectionConnectingTo(target))
        case .connected: String(localized: .connectionConnected)
        case .reconnecting: String(localized: .connectionReconnecting)
        case .retrying: String(localized: .connectionRetrying)
        case .lost: String(localized: .connectionLost)
        case .unreachable: String(localized: .connectionUnreachable)
        case .failed(let reason): String(localized: .connectionError(reason))
        case .other(let value): value
        }
    }

    /// The state in the few words the title's line under the name has room for, as Android's `GameTitle` says it: where
    /// to and why are left to the banner, when one shows, and to VoiceOver, which reads `words`
    var short: String {
        switch self {
        case .connecting: String(localized: .connectionConnecting)
        case .reconnecting: String(localized: .connectionReconnectingShort)
        case .retrying: String(localized: .connectionRetryingShort)
        case .failed: String(localized: .connectionErrorShort)
        default: words
        }
    }

    /// Whether two states are the same but for what they carry (where to, why), as Android compares their classes
    func isLike(_ other: ConnectionState) -> Bool {
        switch (self, other) {
        case (.noEngine, .noEngine), (.disconnected, .disconnected), (.connecting, .connecting),
            (.connected, .connected), (.reconnecting, .reconnecting), (.lost, .lost), (.unreachable, .unreachable),
            (.retrying, .retrying), (.failed, .failed), (.other, .other):
            true
        default: false
        }
    }
}

/// What the game switcher shows and VoiceOver reads, as Android's `GameSheet` and `GameTitle` word it
enum GameSwitcherText {
    /// What VoiceOver says as the game's connection moves to another state, "Aardwolf: Connected", as Android's game
    /// screen does: nil for the first state the screen hears, for a change of where to or why alone, and while the
    /// banner shows, as VoiceOver goes to the banner's own words
    static func connectionAnnouncement(
        name: String, was: ConnectionState?, now: ConnectionState, bannerShown: Bool = false
    ) -> String? {
        guard let was, !was.isLike(now), !bannerShown else { return nil }
        return String(localized: .connectionAnnounce(name, now.words))
    }

    /// The most unread lines a badge counts before it reads "99+"
    static let mostUnreadShown = 99

    /// An open game's unread badge, "99+" past 99; nil with nothing unread
    static func badge(unread: Int) -> String? {
        guard unread > 0 else { return nil }
        if unread > mostUnreadShown { return String(localized: .gameUnreadMany(mostUnreadShown)) }
        return unread.formatted()
    }

    /// What VoiceOver reads for an open game: "Achaea, Connected, 12 new lines, wants attention", no more than the name
    /// and state with neither unread lines nor attention
    static func description(name: String, state: String, unread: Int, attention: Bool) -> String {
        var description = String(localized: .gameState(name, state))
        if unread > 0 {
            description = String(localized: .gameDescriptionMore(description, String(localized: .gameUnread(unread))))
        }
        if attention {
            description = String(localized: .gameDescriptionMore(description, String(localized: .gameWantsAttention)))
        }
        return description
    }

    /// What VoiceOver reads for the game screen's title: "Aardwolf, Connected, game 2 of 3, 5 new lines in other
    /// games", with "another game wants attention" when one does
    static func titleDescription(
        name: String,
        state: String,
        position: (index: Int, count: Int)?,
        scriptsStopped: Bool = false,
        othersUnread: Int,
        othersAttention: Bool
    ) -> String {
        var description =
            if let position {
                String(localized: .gameTitleDescription(name, state, position.index, position.count))
            } else {
                String(localized: .gameState(name, state))
            }
        if scriptsStopped {
            description = String(localized: .gameDescriptionMore(description, String(localized: .gameScriptsStopped)))
        }
        if othersUnread > 0 {
            description = String(
                localized: .gameDescriptionMore(description, String(localized: .gameOthersUnread(othersUnread))))
        }
        if othersAttention {
            description = String(localized: .gameDescriptionMore(description, String(localized: .gameOthersAttention)))
        }
        return description
    }
}
