import Foundation

/// An open game's connection in words, from its last `connection` status as Android's `ConnectionState` reads it:
/// "connected", "connecting" or "connecting <host:port>", "error: <reason>", and anything else as not connected
enum GameConnection: Equatable {
    case connected
    case connecting(to: String?)
    case disconnected
    case error(String)

    init(status: String) {
        if status == "connected" {
            self = .connected
        } else if status == "connecting" {
            self = .connecting(to: nil)
        } else if status.hasPrefix("connecting ") {
            self = .connecting(to: String(status.dropFirst("connecting ".count)))
        } else if status.hasPrefix("error: ") {
            self = .error(String(status.dropFirst("error: ".count)))
        } else {
            self = .disconnected
        }
    }

    /// Connected, or on the way to it: closing the game would end a connection, so the player is asked first
    var live: Bool {
        switch self {
        case .connected, .connecting: true
        case .disconnected, .error: false
        }
    }

    var words: String {
        switch self {
        case .connected: String(localized: .connectionConnected)
        case .connecting(to: nil): String(localized: .connectionConnecting)
        case .connecting(to: let target?): String(localized: .connectionConnectingTo(target))
        case .disconnected: String(localized: .connectionDisconnected)
        case .error(let reason): String(localized: .connectionError(reason))
        }
    }
}

/// What the game switcher shows and VoiceOver reads, as Android's `GameSheet` and `GameTitle` word it
enum GameSwitcherText {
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
        othersUnread: Int,
        othersAttention: Bool
    ) -> String {
        var description =
            if let position {
                String(localized: .gameTitleDescription(name, state, position.index, position.count))
            } else {
                String(localized: .gameState(name, state))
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
