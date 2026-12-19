import MudletCore
import Testing

// A game's connection as the player sees it through Mudlet's own reconnecting and retrying, as Android's
// ProfileSession follows it
@Suite struct ConnectionWatchTests {
    private var watch = ConnectionWatch()

    @discardableResult
    private mutating func status(
        _ was: String?, _ now: String, autoReconnect: Bool = true
    ) -> ConnectionWatch.RetryWait {
        watch.status(was: was, now: now, autoReconnect: autoReconnect)
    }

    private func state(_ connection: String?, autoReconnect: Bool = true) -> ConnectionState {
        watch.state(connection: connection, autoReconnect: autoReconnect, certificateRefused: false)
    }

    @Test mutating func aDropWithReconnectAutomaticallyReconnectsThroughMudletsAttempts() {
        status(nil, "connecting game.example:23")
        status("connecting game.example:23", "connected")
        status("connected", "disconnected")
        #expect(state("disconnected") == .reconnecting)
        status("disconnected", "connecting game.example:23")
        #expect(state("connecting game.example:23") == .reconnecting, "each of Mudlet's attempts, not connecting")
        status("connecting game.example:23", "connected")
        #expect(state("connected") == .connected)
    }

    @Test mutating func aDropWithoutItIsLost() {
        status("connecting game.example:23", "connected", autoReconnect: false)
        status("connected", "disconnected", autoReconnect: false)
        #expect(state("disconnected", autoReconnect: false) == .lost)
    }

    @Test mutating func thePlayersDisconnectIsNoDrop() {
        status("connecting game.example:23", "connected")
        watch.playerActed(disconnecting: true)
        status("connected", "disconnected")
        #expect(state("disconnected") == .disconnected)
    }

    @Test mutating func anAttemptThatFailsIsRetriedUntilMudletStops() {
        #expect(status("connecting game.example:23", "disconnected") == .keep, "no retry seen yet")
        #expect(state("disconnected") == .unreachable)
        status("disconnected", "connecting game.example:23")
        #expect(state("connecting game.example:23") == .retrying, "Mudlet tries again by itself")
        #expect(
            status("connecting game.example:23", "disconnected") == .start, "the app waits for Mudlet's next attempt")
        #expect(state("disconnected") == .retrying)
        watch.noRetry()
        #expect(state("disconnected") == .unreachable, "no attempt came within the wait")
    }

    @Test mutating func anAttemptThatFailsWithoutReconnectAutomaticallyIsUnreachable() {
        #expect(status("connecting game.example:23", "disconnected", autoReconnect: false) == .keep)
        #expect(state("disconnected", autoReconnect: false) == .unreachable)
    }

    @Test mutating func theEnginesReasonOutweighsRetrying() {
        status("connecting game.example:23", "disconnected")
        status("disconnected", "connecting game.example:23")
        #expect(state("connecting game.example:23") == .retrying)
        #expect(state("error: Host not found") == .failed(reason: "Host not found"))
    }

    // As Android's: only a new attempt, a connect or the player's action ends the wait, not a status sent again
    @Test mutating func onlyANewAttemptEndsTheWaitForOne() {
        status("connecting game.example:23", "disconnected")
        status("disconnected", "connecting game.example:23")
        #expect(status("connecting game.example:23", "disconnected") == .start)
        #expect(status("disconnected", "disconnected") == .keep, "sent again")
        #expect(status("disconnected", "error: Host not found") == .keep)
        #expect(status("error: Host not found", "connecting game.example:23") == .stop)
        #expect(status("connecting game.example:23", "connected") == .stop)
    }

    // As Android's: a drop with Reconnect automatically stays reconnecting until it connects or the player acts, with
    // Stop and Reconnect now to end it
    @Test mutating func aDropReconnectsUntilItConnectsOrThePlayerActs() {
        status("connecting game.example:23", "connected")
        status("connected", "disconnected")
        status("disconnected", "connecting game.example:23")
        status("connecting game.example:23", "disconnected")
        watch.noRetry()
        #expect(state("disconnected") == .reconnecting)
    }

    @Test mutating func reconnectingOrStoppingClearsItAll() {
        status("connecting game.example:23", "connected")
        status("connected", "disconnected")
        watch.playerActed(disconnecting: false)
        #expect(state("disconnected") == .disconnected)
        status("connecting game.example:23", "disconnected")
        watch.playerActed(disconnecting: true)
        status("connecting game.example:23", "disconnected")
        #expect(state("disconnected") == .disconnected, "the player's Stop is no failed attempt")
    }

    // Stop between Mudlet's attempts may bring no status: an attempt that comes after it is not the player's, and one
    // that fails is unreachable
    @Test mutating func anAttemptAfterTheStopIsNotThePlayers() {
        status("connecting game.example:23", "connected")
        status("connected", "disconnected")
        watch.playerActed(disconnecting: true)
        status("disconnected", "connecting game.example:23")
        status("connecting game.example:23", "disconnected")
        #expect(state("disconnected") == .unreachable)
    }

    @Test mutating func aRefusedCertificateWhileRetryingSaysWhyItself() {
        status("connecting game.example:23", "disconnected")
        status("disconnected", "connecting game.example:23")
        status("connecting game.example:23", "disconnected")
        #expect(watch.state(connection: "disconnected", autoReconnect: true, certificateRefused: true) == .disconnected)
    }

    @Test mutating func aRefusedCertificateSaysWhyItself() {
        status("connecting game.example:23", "disconnected", autoReconnect: false)
        #expect(
            watch.state(connection: "disconnected", autoReconnect: false, certificateRefused: true) == .disconnected)
    }
}
