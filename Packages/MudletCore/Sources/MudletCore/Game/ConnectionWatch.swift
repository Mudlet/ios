/// What a game's connection statuses say beyond the last one, as Android's ProfileSession follows them: whether it
/// ended without the player's Disconnect (dropped), whether an attempt ended before it connected (unreachable), and
/// whether Mudlet has been seen to try again by itself (retrying), as its "Reconnect automatically" has it do.
public struct ConnectionWatch: Sendable, Hashable {
    /// The connection ended without the player's Disconnect, until it connects again or the player acts. A script's
    /// disconnect() reads as a drop too.
    public private(set) var dropped = false
    /// An attempt ended before it connected, until it connects or the player acts: through any attempt the player did
    /// not ask for, Mudlet's or a script's.
    public private(set) var unreachable = false
    /// Mudlet has been seen to try again by itself while unreachable, until it connects, the player acts, an attempt
    /// comes with "Reconnect automatically" off, or no attempt follows a failed one within `retryWait`.
    public private(set) var retrying = false
    // The player asked to disconnect, so the end that follows is no drop and no failed attempt
    private var disconnectAsked = false

    /// How long after a failed attempt to wait for Mudlet's next: it waits at most a minute between two (ctelnet.cpp's
    /// FAILED_CONNECTION_RETRY_MAX_DELAY), and a failed secure handshake or a script's disconnect() ends its retries
    /// with no status, so none within a little longer means it has stopped. Android's RETRY_WAIT_MS.
    public static let retryWait = Duration.seconds(75)

    public init() {}

    /// The player connected again (Reconnect, Try again) or disconnected (Disconnect, Stop): a drop's state gives way.
    public mutating func playerActed(disconnecting: Bool) {
        reset(disconnectAsked: disconnecting)
    }

    private mutating func reset(disconnectAsked: Bool) {
        dropped = false
        unreachable = false
        retrying = false
        self.disconnectAsked = disconnectAsked
    }

    /// What to do with the wait for Mudlet's next attempt as a status comes: start it (again), at whose end the app
    /// calls `noRetry()`; stop it; or keep it as it is. The app stops it on the player's own action too.
    public enum RetryWait: Sendable, Hashable {
        case start, stop, keep
    }

    /// The status `connection` went from `was` to `now`, each as it comes: the engine calls the app with every one,
    /// where Android's ProfileSession looks for those its link sent together. Only a new attempt or a connect ends a
    /// wait, and a failed attempt starts it again, not a status sent again, as on Android.
    public mutating func status(was: String?, now: String, autoReconnect: Bool) -> RetryWait {
        if now == "connected" {
            reset(disconnectAsked: false)
            return .stop
        }
        if was == "connected" {
            dropped = !disconnectAsked
            disconnectAsked = false
        } else if now.hasPrefix("connecting") {
            // An attempt the player did not ask for after one that could not connect: taken for Mudlet's own retry,
            // though a script's connect() looks the same
            retrying = unreachable && autoReconnect
            // Android keeps the player's Stop until the next end; but Stop between attempts may bring no status, and
            // keeping it would hide the failure of this attempt, which the player never stopped
            disconnectAsked = false
            return .stop
        } else if now == "disconnected", was?.hasPrefix("connecting") == true {
            retrying = unreachable && !disconnectAsked && autoReconnect
            unreachable = !disconnectAsked
            disconnectAsked = false
            if retrying { return .start }
        }
        return .keep
    }

    /// No attempt followed a failed one within `retryWait`: Mudlet has stopped trying. A drop's reconnecting stays, as
    /// on Android, until it connects or the player stops it or reconnects: the banner offers both.
    public mutating func noRetry() {
        retrying = false
    }

    /// The connection as the player sees it, given its last status. A refused certificate ends the attempt too, and
    /// its own question says why, not the guess that the game is down.
    public func state(connection: String?, autoReconnect: Bool, certificateRefused: Bool) -> ConnectionState {
        .of(
            engineAttached: true, connection: connection, dropped: dropped, autoReconnect: autoReconnect,
            unreachable: unreachable && !certificateRefused, retrying: retrying)
    }
}
