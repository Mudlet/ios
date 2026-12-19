import Foundation

/// The game's connection, as the engine's status `connection` says it (Android's docs/protocol.md, "Status keys"):
/// `connecting host:port`, `connected`, `disconnected` or `error: …`.
enum Connection: Equatable, Sendable {
    case connecting(address: String)
    case connected
    case disconnected
    case error(String)

    init(status: String) {
        if status == "connected" {
            self = .connected
        } else if status.hasPrefix("connecting") {
            self = .connecting(address: status.dropFirst("connecting".count).trimmingCharacters(in: .whitespaces))
        } else if status.hasPrefix("error:") {
            self = .error(status.dropFirst("error:".count).trimmingCharacters(in: .whitespaces))
        } else {
            self = .disconnected
        }
    }
}

/// What the banner under the game screen's title offers once the connection ended without the player's Disconnect.
enum ConnectionBanner: Equatable, Sendable {
    /// The connection was up and dropped: Reconnect
    case dropped
    /// A connect ended before it connected, as when the game is down: Try again, with what may be wrong
    case failedToConnect
    /// The engine said why it could not connect: Try again
    case error(String)

    /// The banner once the connection goes from `old` to `new`, given the one shown and whether the player asked to
    /// disconnect. A new connect takes the banner away.
    static func after(
        _ old: Connection, _ new: Connection, shown: ConnectionBanner?, playerDisconnected: Bool
    ) -> ConnectionBanner? {
        switch new {
        case .connecting, .connected:
            return nil
        case .error(let reason):
            return .error(reason)
        case .disconnected:
            if playerDisconnected { return nil }
            switch old {
            case .connected: return .dropped
            case .connecting: return .failedToConnect
            case .disconnected, .error: return shown
            }
        }
    }
}
