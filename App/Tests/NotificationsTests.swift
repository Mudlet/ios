import Foundation
import MudletCore
import Testing
import UserNotifications

@testable import Mudlet

// What the notifications say: a tell filed under its game, and a game's new text with its count, the line only when
// given, never a sound; how they show with the app in the foreground, and how they go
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

    @Test func theSuspensionWarningNamesEveryGameUnderNoneAndGoesAsTheAppIsBack() {
        let now = Date()
        let content = GameNotifications.suspensionWarning(["Achaea", "Aardwolf"], at: now)
        #expect(content.body.contains("Achaea") && content.body.contains("Aardwolf"))
        #expect(content.categoryIdentifier == GameNotificationNames.awayCategory)
        #expect(content.userInfo[GameNotificationNames.profileKey] == nil)
        let posted = UNNotificationRequest(identifier: "away.warning", content: content, trigger: nil)
        #expect(GameNotifications.expiredTells([posted], at: now) == ["away.warning"])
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
        notifications.opened = {
            brought.append($0)
            return true
        }
        #expect(brought == ["Achaea"])
        notifications.tapped("Aardwolf")
        #expect(brought == ["Achaea", "Aardwolf"])
    }

    // On a launch from a tap the engine reopens the game only after the screen is there: the tap waits for it
    @Test func aTapOnAGameNotOpenYetWaitsForIt() {
        let notifications = GameNotifications()
        var open: Set<String> = []
        var brought: [String] = []
        notifications.opened = { game in
            guard open.contains(game) else { return false }
            brought.append(game)
            return true
        }
        notifications.tapped("Achaea")
        #expect(brought.isEmpty)
        open.insert("Achaea")
        notifications.gamesChanged()
        #expect(brought == ["Achaea"])
        notifications.gamesChanged()
        #expect(brought == ["Achaea"], "once")
    }

    // A waiting tap goes as another tap is answered or the app goes to the background: the game is never pulled to the
    // front long after, as the player opens it themselves
    @Test func aWaitingTapGoesAsAnotherIsAnsweredOrTheAppLeaves() {
        let notifications = GameNotifications()
        var open: Set<String> = ["Aardwolf"]
        var brought: [String] = []
        notifications.opened = { game in
            guard open.contains(game) else { return false }
            brought.append(game)
            return true
        }
        notifications.tapped("Achaea")
        notifications.tapped("Aardwolf")
        open.insert("Achaea")
        notifications.gamesChanged()
        #expect(brought == ["Aardwolf"])

        notifications.tapped("Lusternia")
        notifications.appActive = false
        notifications.gamesChanged()
        open.insert("Lusternia")
        notifications.gamesChanged()
        #expect(brought == ["Aardwolf", "Lusternia"], "inactive, as at launch, still waits")

        notifications.tapped("Imperian")
        notifications.leftForTheBackground()
        open.insert("Imperian")
        notifications.gamesChanged()
        #expect(brought == ["Aardwolf", "Lusternia"])
    }

    @Test func aWaitingTapGoesAsThePlayerGoesToAnotherGameAndNotAsTheEngineRestoresOne() {
        let notifications = GameNotifications()
        var open: Set<String> = []
        var brought: [String] = []
        notifications.opened = { game in
            guard open.contains(game) else { return false }
            brought.append(game)
            return true
        }
        notifications.tapped("Achaea")
        #expect(!notifications.shown("Aardwolf", byPlayer: false))
        open.insert("Achaea")
        notifications.gamesChanged()
        #expect(brought == ["Achaea"])

        open = []
        notifications.tapped("Achaea")
        #expect(notifications.shown("achaea", byPlayer: true), "the one it waited for")
        notifications.tapped("Achaea")
        #expect(!notifications.shown("Aardwolf", byPlayer: true))
        open.insert("Achaea")
        notifications.gamesChanged()
        #expect(brought == ["Achaea"], "not taken from the game the player went to")
    }

    @Test func whatIsOverAGameBroughtForwardClosesOnceNothingTypedIsLeftInIt() {
        let brought = BroughtForward()
        let (form, dialog) = (UUID(), UUID())
        brought.again()
        #expect(brought.times == 1)
        brought.stays(form, inAGame: false)
        brought.stays(dialog, inAGame: true)
        #expect(brought.gameStays)
        brought.again("Achaea")
        #expect(brought.notice?.text == "Achaea opens when you close this.")
        brought.goes(dialog)
        #expect(!brought.gameStays)
        #expect(brought.times == 1, "the form still holds something")
        brought.goes(form)
        #expect(brought.times == 2)
        #expect(brought.notice == nil)
        brought.goes(form)
        #expect(brought.times == 2)

        brought.stays(form, inAGame: false)
        brought.goes(form)
        #expect(brought.times == 2, "no game was brought forward meanwhile")
    }

    @Test func aGameIsHeldUntilItIsTaken() {
        let brought = BroughtForward()
        let form = UUID()
        brought.stays(form, inAGame: true)
        brought.hold(front: "Aardwolf")
        #expect(brought.notice?.text == "Aardwolf opens when you close this.")
        brought.hold(tapped: "Achaea")
        brought.hold(front: "Aardwolf")
        #expect(brought.notice?.text == "Achaea opens when you close this.", "the player's own choice")
        brought.goes(form)
        #expect(brought.notice == nil)
        #expect(brought.takeHeld() == .tapped("Achaea"))
        #expect(brought.takeHeld() == nil)
        brought.hold(front: "Aardwolf")
        #expect(brought.takeHeld() == .front)
    }

    @Test func whatIsSentLeavesItsScreenUp() {
        let brought = BroughtForward()
        let line = UUID()
        brought.stays(line, inAGame: false)
        brought.again()
        brought.goes(line, closes: false)
        #expect(brought.times == 0)
        brought.again()
        #expect(brought.times == 1)
    }

    @Test func newTextShowsInTheListOnlyWhileTheAppIsNotActive() {
        #expect(GameNotifications.presentation(category: "newText", active: true).isEmpty)
        #expect(GameNotifications.presentation(category: "newText", active: false) == [.list])
        #expect(GameNotifications.presentation(category: "tells", active: true) == [.banner, .list])
        #expect(GameNotifications.presentation(category: "tells", active: false) == [.banner, .list, .sound])
        #expect(GameNotifications.presentation(category: "away", active: true) == [.banner, .list])
        #expect(GameNotifications.presentation(category: "away", active: false) == [.banner, .list, .sound])
    }

    @Test func aTellCarriesWhenItGoesWhichOutlivesTheApp() {
        let now = Date(timeIntervalSince1970: 1_000)
        let content = GameNotifications.tell(game: "Achaea", title: "Tell", text: "Hi", expires: now)
        #expect(content.userInfo["expires"] as? Double == 1_000)
        #expect(content.userInfo["profile"] as? String == "Achaea")
        let requests = [
            UNNotificationRequest(identifier: "tells.due", content: content, trigger: nil),
            UNNotificationRequest(
                identifier: "tells.later",
                content: GameNotifications.tell(game: "", title: "T", text: "", expires: now.addingTimeInterval(1)),
                trigger: nil),
            UNNotificationRequest(
                identifier: "tells.kept", content: GameNotifications.tell(game: "", title: "T", text: ""), trigger: nil),
        ]
        #expect(GameNotifications.expiredTells(requests, at: now) == ["tells.due"])
    }

    @Test func removingTakesWhatIOSHasNotDeliveredYetToo() {
        let removed = RemovedNotifications()
        GameNotifications.remove(["newText.Achaea"], from: removed)
        #expect(removed.pending == ["newText.Achaea"])
        #expect(removed.delivered == ["newText.Achaea"])
    }

    // Not now is the last of the explanation, whatever iOS would say
    @Test func turnedDownIsNotExplainedAgain() async throws {
        let suite = "notifications-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let notifications = GameNotifications()
        notifications.decline(defaults)
        #expect(defaults.bool(forKey: "notificationsDeclined"), "Android's preference's name, a stored name")
        #expect(await notifications.shouldExplain(defaults) == false)
    }
}

private final class RemovedNotifications: NotificationRemoving {
    var pending: [String] = []
    var delivered: [String] = []

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        pending += identifiers
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        delivered += identifiers
    }
}
