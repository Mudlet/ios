import MudletCore
import Testing

// The open games' text reaching the "new game text" notifications while the app is away, as Android's engine tells
// its EngineNotifications
@MainActor @Suite struct GameAlertsTests {
    final class Posted: GameNotificationPosting {
        var shown: [GameNotices.Show] = []
        var cancelled: [[String]] = []
        func postTell(game: String, title: String, text: String, expireMs: Int) {}
        func show(_ show: GameNotices.Show) { shown.append(show) }
        func cancelNewText(_ games: [String]) { cancelled.append(games) }
    }

    let posted = Posted()
    let games = OpenGames(appActive: true)
    let alerts: GameAlerts

    init() {
        alerts = GameAlerts(games: games, poster: posted, withText: { false })
        games.opened("Achaea", state: .loaded)
        games.opened("Aardwolf", state: .loaded)
    }

    @Test func aGameThatAsksWhileTheAppIsAwayIsNoticedAndFollowsItsCount() {
        alerts.appState(active: false)
        games.line("Achaea", text: "A dragon lands.", isPrompt: false)
        #expect(posted.shown.isEmpty, "text alone asks for no one")
        games.attention("Achaea")
        #expect(posted.shown == [GameNotices.Show(game: "Achaea", unread: 1, latest: nil)])
        games.line("Achaea", text: "It roars.", isPrompt: false)
        #expect(posted.shown.last == GameNotices.Show(game: "Achaea", unread: 2, latest: nil))
    }

    @Test func anAppThatStartsInTheBackgroundIsAwayFromTheStart() {
        let away = OpenGames(appActive: false)
        let alerts = GameAlerts(games: away, poster: posted, withText: { false })
        away.opened("Achaea", state: .loaded)
        away.attention("Achaea")
        #expect(posted.shown == [GameNotices.Show(game: "Achaea", unread: 0, latest: nil)])
        // Kept to here: OpenGames holds it only weakly
        _ = alerts
    }

    // A line a script changed or deleted stays counted, as Android's engine counts it, so is no new notice
    @Test func aChangedLineIsNoNewNotice() {
        alerts.appState(active: false)
        games.attention("Achaea")
        games.line("Achaea", text: "A dragon lands.", isPrompt: false, lineId: 7)
        let shown = posted.shown.count
        games.lineUpdated("Achaea", lineId: 7, text: "A red dragon lands.", isPrompt: false, deleted: false)
        games.cleared("Achaea")
        #expect(posted.shown.count == shown)
    }

    @Test func nothingWhileTheAppIsInFront() {
        games.attention("Achaea")
        games.line("Achaea", text: "A dragon lands.", isPrompt: false)
        #expect(posted.shown.isEmpty)
    }

    @Test func theNewestLineOnlyWhenThePlayerAllowsIt() {
        let others = OpenGames(appActive: true)
        others.opened("Aardwolf", state: .loaded)
        let shown = GameAlerts(games: others, poster: posted, withText: { true })
        shown.appState(active: false)
        others.attention("Aardwolf")
        others.line("Aardwolf", text: "Someone tells you: hi", isPrompt: false)
        #expect(posted.shown.last == GameNotices.Show(game: "Aardwolf", unread: 1, latest: "Someone tells you: hi"))
    }

    @Test func thePlayersChoiceIsReadAsEachNoticeIsMade() {
        let others = OpenGames(appActive: true)
        others.opened("Aardwolf", state: .loaded)
        var withText = false
        let shown = GameAlerts(games: others, poster: posted, withText: { withText })
        shown.appState(active: false)
        others.attention("Aardwolf")
        withText = true
        others.line("Aardwolf", text: "Someone tells you: hi", isPrompt: false)
        #expect(posted.shown.last?.latest == "Someone tells you: hi")
    }

    @Test func comingBackTakesTheNoticesAway() {
        alerts.appState(active: false)
        games.attention("Achaea")
        games.attention("Aardwolf")
        games.opened("Lusternia", state: .loaded)
        alerts.appState(active: true)
        #expect(posted.cancelled == [["Aardwolf", "Achaea"]], "Lusternia had none")
        #expect(games.appActive)
    }

    @Test func comingBackWithNoNoticesTakesNothingAway() {
        alerts.appState(active: false)
        alerts.appState(active: true)
        #expect(posted.cancelled.isEmpty)
    }

    @Test func aClosedGameTakesItsNoticeAway() {
        alerts.appState(active: false)
        games.attention("Achaea")
        alerts.closed("Achaea")
        alerts.closed("Aardwolf")
        #expect(posted.cancelled == [["Achaea"]], "Aardwolf had none")
    }
}
