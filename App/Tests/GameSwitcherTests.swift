import Testing

@testable import Mudlet

@MainActor
struct GameSwitcherTests {
    @Test func theConnectionReadsAsAndroidsDoes() {
        #expect(GameConnection(status: "connected") == .connected)
        #expect(GameConnection(status: "connecting") == .connecting(to: nil))
        #expect(GameConnection(status: "connecting aardmud.org:4000") == .connecting(to: "aardmud.org:4000"))
        #expect(GameConnection(status: "error: Connection refused") == .error("Connection refused"))
        #expect(GameConnection(status: "disconnected") == .disconnected)
        #expect(GameConnection(status: "") == .disconnected)
        #expect(GameConnection(status: "connecting aardmud.org:4000").words == "Connecting to aardmud.org:4000…")
        #expect(GameConnection(status: "error: Connection refused").words == "Connection error: Connection refused")
    }

    @Test func aBadgeCountsTo99() {
        #expect(GameSwitcherText.badge(unread: 0) == nil)
        #expect(GameSwitcherText.badge(unread: 1) == "1")
        #expect(GameSwitcherText.badge(unread: 99) == "99")
        #expect(GameSwitcherText.badge(unread: 100) == "99+")
        #expect(GameSwitcherText.badge(unread: 12_345) == "99+")
    }

    @Test func aRowSaysWhatItsBadgesShow() {
        let connected = GameConnection.connected.words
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
        let connected = GameConnection.connected.words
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

    @Test func closingAGameFocusesTheOneAfterElseTheOneBefore() {
        let names = ["Achaea", "Aardwolf", "Imperian"]
        #expect(GameSwitcherSheet.focusAfterClosing("Achaea", in: names) == "Aardwolf")
        #expect(GameSwitcherSheet.focusAfterClosing("Aardwolf", in: names) == "Imperian")
        #expect(GameSwitcherSheet.focusAfterClosing("Imperian", in: names) == "Aardwolf")
        #expect(GameSwitcherSheet.focusAfterClosing("Achaea", in: ["Achaea"]) == nil)
        #expect(GameSwitcherSheet.focusAfterClosing("Lusternia", in: names) == nil)
    }
}
