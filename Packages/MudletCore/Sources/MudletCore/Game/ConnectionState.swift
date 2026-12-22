/// The game connection as the player sees it: status `connection` (Android's docs/protocol.md, "Status keys"), whether
/// it ended without the player's Disconnect (dropped), and whether a connection attempt ended before it connected
/// (unreachable). The words and the icon for each are the app's.
public enum ConnectionState: Sendable, Hashable {
    /// The UI is not attached to the engine, so it knows nothing of the game.
    case noEngine
    /// Not connected, by the player's Disconnect or as it has not connected yet.
    case disconnected
    case connecting(target: String?)
    case connected
    /// It dropped, and the profile's "Reconnect automatically" has Mudlet dial again on its own.
    case reconnecting
    /// It dropped, and nothing dials again until the player does.
    case lost
    /// A connection attempt ended before it connected, as when the game is down, and Mudlet is not seen retrying.
    case unreachable
    /// A connection attempt ended before it connected, and Mudlet has been seen to try again by itself, as the
    /// profile's "Reconnect automatically" has it do.
    case retrying
    case failed(reason: String)
    /// A value this app does not know yet, shown as the engine sent it.
    case other(value: String)

    /// connection is nil when the engine has never connected, which reads as disconnected. While dropped, Mudlet's own
    /// retries (with autoReconnect) read as reconnecting, not as each attempt's connecting and disconnected.
    /// unreachable reads as unreachable once disconnected or, once Mudlet has been seen to try again (retrying) with
    /// autoReconnect still on, as retrying through its attempts; a drop and an error outweigh it.
    public static func of(
        engineAttached: Bool,
        connection: String?,
        dropped: Bool = false,
        autoReconnect: Bool = false,
        unreachable: Bool = false,
        retrying: Bool = false
    ) -> ConnectionState {
        guard engineAttached else { return .noEngine }
        if connection == "connected" { return .connected }
        if dropped && autoReconnect { return .reconnecting }
        if unreachable && retrying && autoReconnect && !(connection.map { after("error: ", in: $0) != nil } ?? false) {
            return .retrying
        }
        guard let connection, connection != "disconnected" else { return ended(dropped: dropped, unreachable: unreachable) }
        if connection == "connecting" { return .connecting(target: nil) }
        if let target = after("connecting ", in: connection) { return .connecting(target: target) }
        if let reason = after("error: ", in: connection) { return .failed(reason: reason) }
        return .other(value: connection)
    }

    /// An open game's connection from its last `connection` status, empty until the first, as Android's
    /// `ConnectionState.of` reads a status.
    public init(openGame game: OpenGame) {
        self = .of(engineAttached: true, connection: game.connection.isEmpty ? nil : game.connection)
    }

    private static func ended(dropped: Bool, unreachable: Bool) -> ConnectionState {
        if dropped { return .lost }
        if unreachable { return .unreachable }
        return .disconnected
    }

    // Kotlin's startsWith and removePrefix, which compare UTF-16 units where Swift's hasPrefix compares characters
    private static func after(_ prefix: String, in text: String) -> String? {
        guard text.utf16.starts(with: prefix.utf16) else { return nil }
        return String(Substring(text.utf16.dropFirst(prefix.utf16.count)))
    }

    /// The connection ended without the player asking: the game title says so in the error colour, and a banner shows.
    public var trouble: Bool {
        switch self {
        case .lost, .reconnecting, .retrying, .unreachable, .failed: true
        default: false
        }
    }

    /// Connected, or on the way to it: closing the game would end a connection.
    public var live: Bool {
        switch self {
        case .connected, .connecting, .reconnecting, .retrying: true
        default: false
        }
    }

    /// Ended, or left to Mudlet's own tries: a tap on the game to connect it connects it now, as the banner's Reconnect
    /// now does. Reconnecting too, as it stays once Mudlet has stopped trying (`ConnectionWatch.noRetry`)
    public var takesConnect: Bool {
        switch self {
        case .disconnected, .lost, .unreachable, .reconnecting, .retrying, .failed: true
        default: false
        }
    }

    /// Mudlet is trying again by itself, after a drop or a failed connect: the banner offers Stop with Reconnect now.
    public var mudletRetries: Bool { self == .reconnecting || self == .retrying }

    /// Whether Disconnect has a connection, or Mudlet's retries, to stop.
    public var canDisconnect: Bool { self != .noEngine && self != .disconnected && self != .lost && self != .unreachable }
}
