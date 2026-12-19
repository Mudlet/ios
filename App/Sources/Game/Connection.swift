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
