import MudletCore
import Testing

// The "new game text" notices: none in front, one per game that asked for attention, following its count
@MainActor @Suite struct GameNoticesTests {
    let notices = GameNotices()
    let game = "Achaea"
    let other = "Aardwolf"
    let quiet = "Lusternia"
    let line = "A dragon lands beside you."

    init() {
        _ = notices.appState(away: true)
    }

    private func text(
        _ name: String? = nil, unread: Int, attention: Bool = false, withText: Bool = false, latest: String? = nil
    ) -> GameNotices.Show? {
        notices.text(
            game: name ?? game, unread: unread, latest: latest ?? line, attention: attention, withText: withText)
    }

    private func show(_ name: String, _ unread: Int, _ latest: String? = nil) -> GameNotices.Show {
        GameNotices.Show(game: name, unread: unread, latest: latest)
    }

    @Test func nothingWhileTheAppIsInFront() {
        let inFront = GameNotices()
        #expect(inFront.text(game: game, unread: 3, latest: line, attention: true, withText: true) == nil)
        _ = notices.appState(away: false)
        #expect(text(unread: 3, attention: true) == nil)
    }

    @Test func textAloneIsNoNoticeUntilTheGameAsksForAttention() {
        #expect(text(unread: 1) == nil)
        #expect(text(unread: 2) == nil)
        #expect(text(unread: 2, attention: true) == show(game, 2))
    }

    @Test func oneNoticePerGameFollowsItsCount() {
        #expect(text(unread: 1, attention: true) == show(game, 1))
        #expect(text(unread: 1) == nil)
        #expect(text(unread: 1, attention: true) == nil)
        #expect(text(unread: 5) == show(game, 5))
        #expect(text(other, unread: 9) == nil)
        #expect(text(other, unread: 9, attention: true) == show(other, 9))
    }

    @Test func theLatestLineOnlyWhenThePlayerAllowsIt() {
        #expect(text(unread: 1, attention: true, withText: true) == show(game, 1, line))
        #expect(text(unread: 2, withText: true, latest: "  ") == show(game, 2))
        #expect(text(unread: 3, withText: false) == show(game, 3))
    }

    @Test func comingBackTakesThemAllAway() {
        _ = text(unread: 1, attention: true)
        _ = text(other, unread: 1, attention: true)
        _ = text(quiet, unread: 4)
        #expect(notices.appState(away: false) == [game, other])
        #expect(notices.appState(away: false).isEmpty)
    }

    @Test func eachLeavingStartsAfresh() {
        _ = text(unread: 1, attention: true)
        _ = notices.appState(away: false)
        #expect(notices.appState(away: true).isEmpty)
        #expect(text(unread: 2) == nil)
        #expect(text(unread: 2, attention: true) == show(game, 2))
    }

    @Test func beingToldAgainTheAppIsAwayIsNoNewLeaving() {
        // As the app's state is told again while it stays away: the notices shown still go as it comes back
        #expect(text(unread: 1, attention: true) == show(game, 1))
        #expect(notices.appState(away: true).isEmpty)
        #expect(text(unread: 2) == show(game, 2))
        #expect(notices.appState(away: false) == [game])
    }

    @Test func aClosedGameTakesItsNoticeAway() {
        _ = text(unread: 1, attention: true)
        _ = text(other, unread: 1, attention: true)
        #expect(notices.closed(game))
        #expect(!notices.closed(game))
        #expect(!notices.closed(quiet))
        #expect(notices.appState(away: false) == [other])
    }

    @Test func theNamesAreStoredNames() {
        #expect(GameNotificationNames.tellsCategory == "tells")
        #expect(GameNotificationNames.newTextCategory == "newText")
        #expect(GameNotificationNames.profileKey == "profile")
        #expect(GameNotificationNames.expiresKey == "expires")
        #expect(GameNotificationNames.newTextIdentifier("Achaea") == "newText.Achaea")
    }
}
