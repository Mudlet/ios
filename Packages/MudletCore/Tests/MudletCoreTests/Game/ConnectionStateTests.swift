import Testing
@testable import MudletCore

/// The connection as the player sees it, from the engine's status and what the UI saw of its changes.
struct ConnectionStateTests {
    @Test func aConnectThatEndedBeforeItConnectedIsUnreachable_withTroubleAndNothingToDisconnect() {
        let state = ConnectionState.of(engineAttached: true, connection: "disconnected", unreachable: true)
        #expect(state == .unreachable)
        #expect(state.trouble)
        #expect(!state.live)
        #expect(!state.canDisconnect)
    }

    @Test func aTapConnectsAGameWhoseConnectionEnded_notOneConnectedOrOnItsWay() {
        for state in [ConnectionState.disconnected, .lost, .unreachable, .retrying, .failed(reason: "refused")] {
            #expect(state.takesConnect, "\(state)")
        }
        for state in [
            ConnectionState.noEngine, .connecting(target: nil), .connected, .reconnecting, .other(value: "new"),
        ] {
            #expect(!state.takesConnect, "\(state)")
        }
    }

    @Test func onceMudletIsSeenTryingAgainByItselfItIsRetrying_throughEachAttempt_withTroubleAndStop() {
        for connection in ["disconnected", "connecting", "connecting mud.example.com:23"] {
            let state = ConnectionState.of(engineAttached: true, connection: connection, autoReconnect: true, unreachable: true, retrying: true)
            #expect(state == .retrying, "\(connection)")
            #expect(state.trouble)
            #expect(state.live)
            #expect(state.canDisconnect)
        }
    }

    @Test func notBeforeMudletIsSeenTryingAgain_norWithReconnectAutomaticallyOff_norOverADropAnErrorOrAConnection() {
        #expect(ConnectionState.of(engineAttached: true, connection: "disconnected", autoReconnect: true, unreachable: true) == .unreachable)
        #expect(ConnectionState.of(engineAttached: true, connection: "disconnected", unreachable: true, retrying: true) == .unreachable)
        func of(_ connection: String, dropped: Bool = false) -> ConnectionState {
            ConnectionState.of(engineAttached: true, connection: connection, dropped: dropped, autoReconnect: true, unreachable: true, retrying: true)
        }
        #expect(of("disconnected", dropped: true) == .reconnecting)
        #expect(of("error: refused") == .failed(reason: "refused"))
        #expect(of("connected") == .connected)
    }

    @Test func mudletRetriesOnlyWhileItReconnectsOrRetries_soOnlyThenTheBannerOffersStop() {
        #expect(ConnectionState.reconnecting.mudletRetries)
        #expect(ConnectionState.retrying.mudletRetries)
        for state: ConnectionState in [.lost, .unreachable, .failed(reason: "refused"), .connecting(target: nil), .connected] {
            #expect(!state.mudletRetries, "\(state)")
        }
    }

    @Test func aDropOrANewAttemptOutweighsIt() {
        #expect(ConnectionState.of(engineAttached: true, connection: "disconnected", dropped: true, unreachable: true) == .lost)
        #expect(ConnectionState.of(engineAttached: true, connection: "connecting", unreachable: true) == .connecting(target: nil))
        #expect(
            ConnectionState.of(engineAttached: true, connection: "connecting mud.example.com:23", unreachable: true)
                == .connecting(target: "mud.example.com:23")
        )
        #expect(ConnectionState.of(engineAttached: true, connection: "connected", unreachable: true) == .connected)
    }
}
