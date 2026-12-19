import MudletCore
import Testing

@testable import Mudlet

@MainActor
struct GameSwitcherTests {
    @Test func anOpenGamesStateReadsAsAndroidsSheetSaysIt() {
        func words(_ status: String) -> String {
            var game = OpenGame(name: "Aardwolf", state: .loaded)
            game.connection = status
            return ConnectionState(openGame: game).words
        }
        #expect(words("") == "Disconnected")
        #expect(words("disconnected") == "Disconnected")
        #expect(words("connected") == "Connected")
        #expect(words("connecting") == "Connecting…")
        #expect(words("connecting aardmud.org:4000") == "Connecting to aardmud.org:4000…")
        #expect(words("error: Connection refused") == "Connection error: Connection refused")
        // A status the app does not know yet, shown as the engine sent it
        #expect(words("proxying") == "proxying")
        #expect(ConnectionState.reconnecting.words == "Connection lost, reconnecting automatically")
    }

    // The title's line under the name, in the few words it has room for, as Android's GameTitle; the banner says the rest
    @Test func theTitleSaysTheStateShort() {
        #expect(ConnectionState.connecting(target: "aardmud.org:4000").short == "Connecting…")
        #expect(ConnectionState.reconnecting.short == "Reconnecting…")
        #expect(ConnectionState.retrying.short == "Trying again…")
        #expect(ConnectionState.failed(reason: "Connection refused").short == "Connection error")
        #expect(ConnectionState.lost.short == ConnectionState.lost.words)
        #expect(ConnectionState.connected.short == "Connected")
    }

    @Test func aBadgeCountsTo99() {
        #expect(GameSwitcherText.badge(unread: 0) == nil)
        #expect(GameSwitcherText.badge(unread: 1) == "1")
        #expect(GameSwitcherText.badge(unread: 99) == "99")
        #expect(GameSwitcherText.badge(unread: 100) == "99+")
        #expect(GameSwitcherText.badge(unread: 12_345) == "99+")
    }

    @Test func aRowSaysWhatItsBadgesShow() {
        let connected = ConnectionState.connected.words
        #expect(
            GameSwitcherText.description(name: "Achaea", state: connected, unread: 0, attention: false)
                == "Achaea, Connected")
        #expect(
            GameSwitcherText.description(name: "Achaea", state: connected, unread: 1, attention: false)
                == "Achaea, Connected, 1 new line")
        #expect(
            GameSwitcherText.description(name: "Achaea", state: connected, unread: 12, attention: true)
                == "Achaea, Connected, 12 new lines, wants attention")
        #expect(
            GameSwitcherText.description(name: "Achaea", state: connected, unread: 0, attention: true)
                == "Achaea, Connected, wants attention")
    }

    @Test func theTitleSaysWhereTheGameIsAndWhatTheOthersShowed() {
        let connected = ConnectionState.connected.words
        #expect(
            GameSwitcherText.titleDescription(
                name: "Aardwolf", state: connected, position: (2, 3), othersUnread: 5, othersAttention: false)
                == "Aardwolf, Connected, game 2 of 3, 5 new lines in other games")
        #expect(
            GameSwitcherText.titleDescription(
                name: "Aardwolf", state: connected, position: (1, 2), othersUnread: 1, othersAttention: true)
                == "Aardwolf, Connected, game 1 of 2, 1 new line in other games, another game wants attention")
        #expect(
            GameSwitcherText.titleDescription(
                name: "Aardwolf", state: connected, position: nil, othersUnread: 0, othersAttention: false)
                == "Aardwolf, Connected")
    }

    @Test func aNewKindOfConnectionStateIsSaidWithTheGamesName() {
        #expect(
            GameSwitcherText.connectionAnnouncement(
                name: "Aardwolf", was: .connecting(target: "aardmud.org"), now: .connected)
                == "Aardwolf: Connected")
        #expect(
            GameSwitcherText.connectionAnnouncement(name: "Aardwolf", was: .connected, now: .reconnecting)
                == "Aardwolf: \(ConnectionState.reconnecting.words)")
    }

    @Test func whatTheGameScreenHearsIsSaid() {
        #expect(
            GameSwitcherText.connectionAnnouncement(name: "Aardwolf", was: .connected, now: .disconnected)
                == "Aardwolf: Disconnected", "the player's Disconnect, which shows no banner")
        #expect(
            GameSwitcherText.connectionAnnouncement(
                name: "Aardwolf", was: .connecting(target: nil), now: .failed(reason: "refused"))
                == "Aardwolf: \(ConnectionState.failed(reason: "refused").words)")
    }

    @Test func aChangeTheBannerShowsIsLeftToTheBanner() {
        #expect(
            GameSwitcherText.connectionAnnouncement(
                name: "Aardwolf", was: .connected, now: .disconnected, bannerShown: true) == nil)
    }

    @Test func eachStateIsLikeItself() {
        let states: [ConnectionState] = [
            .noEngine, .disconnected, .connecting(target: nil), .connected, .reconnecting, .lost, .unreachable,
            .retrying, .failed(reason: "x"), .other(value: "x"),
        ]
        for state in states { #expect(state.isLike(state), "\(state)") }
        #expect(!ConnectionState.connected.isLike(.disconnected))
    }

    @Test func theFirstStateHeardAndAChangeOfTargetOrReasonAloneAreNotSaid() {
        #expect(GameSwitcherText.connectionAnnouncement(name: "Aardwolf", was: nil, now: .connected) == nil)
        #expect(GameSwitcherText.connectionAnnouncement(name: "Aardwolf", was: .connected, now: .connected) == nil)
        #expect(
            GameSwitcherText.connectionAnnouncement(
                name: "Aardwolf", was: .connecting(target: nil), now: .connecting(target: "aardmud.org")) == nil)
        #expect(
            GameSwitcherText.connectionAnnouncement(
                name: "Aardwolf", was: .failed(reason: "refused"), now: .failed(reason: "timed out")) == nil)
    }

    @Test func theTitleSaysTheEmergencyStopHoldsTheScriptsAfterTheState() {
        let connected = ConnectionState.connected.words
        #expect(
            GameSwitcherText.titleDescription(
                name: "Aardwolf", state: connected, position: (2, 3), scriptsStopped: true, othersUnread: 5,
                othersAttention: false)
                == "Aardwolf, Connected, game 2 of 3, scripts stopped, 5 new lines in other games")
        #expect(
            GameSwitcherText.titleDescription(
                name: "Aardwolf", state: connected, position: nil, scriptsStopped: true, othersUnread: 0,
                othersAttention: false)
                == "Aardwolf, Connected, scripts stopped")
    }

    @Test func closingAGameFocusesTheOneAfterElseTheOneBefore() {
        let names = ["Achaea", "Aardwolf", "Imperian"]
        #expect(GameSwitcherSheet.focusAfterClosing("Achaea", in: names) == "Aardwolf")
        #expect(GameSwitcherSheet.focusAfterClosing("Aardwolf", in: names) == "Imperian")
        #expect(GameSwitcherSheet.focusAfterClosing("Imperian", in: names) == "Aardwolf")
        #expect(GameSwitcherSheet.focusAfterClosing("Achaea", in: ["Achaea"]) == nil)
        #expect(GameSwitcherSheet.focusAfterClosing("Lusternia", in: names) == nil)
    }
}
