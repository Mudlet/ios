import Testing
import UserNotifications

@testable import Mudlet

// What the notifications say: a tell filed under its game, and a game's new text with its count, the line only when
// given, never a sound
@MainActor struct NotificationsTests {
    @Test func aTellIsFiledUnderItsGameAndOpensIt() {
        let content = GameNotifications.tell(game: "Achaea", title: "Tell", text: "Bob says hi")
        #expect(content.title == "Tell")
        #expect(content.body == "Bob says hi")
        #expect(content.subtitle == "Achaea")
        #expect(content.threadIdentifier == "Achaea")
        #expect(content.categoryIdentifier == "tells")
        #expect(content.userInfo["profile"] as? String == "Achaea")
    }

    @Test func aTellFromNoGameOpensNone() {
        let content = GameNotifications.tell(game: "", title: "Tell", text: "Hi")
        #expect(content.userInfo["profile"] == nil)
        #expect(content.threadIdentifier.isEmpty)
    }

    @Test func newTextShowsTheLineOnlyWhenGiven() {
        let withLine = GameNotifications.newText(game: "Achaea", unread: 3, latest: "A dragon lands.")
        #expect(withLine.title == "Achaea")
        #expect(withLine.body == "A dragon lands.")
        #expect(withLine.subtitle == "3 new lines")
        #expect(withLine.categoryIdentifier == "newText")
        #expect(withLine.interruptionLevel == .passive)
        #expect(withLine.sound == nil)

        let countOnly = GameNotifications.newText(game: "Achaea", unread: 1, latest: nil)
        #expect(countOnly.body == "1 new line")
        #expect(countOnly.subtitle.isEmpty)

        let attention = GameNotifications.newText(game: "Achaea", unread: 0, latest: nil)
        #expect(attention.body == "Wants your attention")
    }

    @Test func aTapBeforeAnyScreenWaitsForOne() {
        let notifications = GameNotifications()
        var brought: [String] = []
        notifications.tapped("Achaea")
        #expect(brought.isEmpty)
        notifications.opened = { brought.append($0) }
        #expect(brought == ["Achaea"])
        notifications.tapped("Aardwolf")
        #expect(brought == ["Achaea", "Aardwolf"])
    }
}
