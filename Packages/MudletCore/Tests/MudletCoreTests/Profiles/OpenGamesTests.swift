@testable import MudletCore
import Observation
import Testing

// The games open at once: which is in front as they open and close, moving between them, and what each showed while
// the player looked elsewhere
@MainActor @Suite struct OpenGamesTests {
    let open = OpenGames(appActive: true)

    init() {
        for name in ["Achaea", "Aardwolf", "Discworld"] {
            open.opened(name, state: .starting)
        }
    }

    @Test func theLastOpenedIsInFrontInTheOrderOpened() {
        #expect(open.games.map(\.name) == ["Achaea", "Aardwolf", "Discworld"])
        #expect(open.front == "Discworld")
        #expect(open.frontPosition! == (3, 3))
        open.opened("Achaea", state: .loaded)
        #expect(open.games.map(\.name) == ["Achaea", "Aardwolf", "Discworld"])
        #expect(open.front == "Achaea")
        #expect(open.game("Achaea")?.state == .loaded)
    }

    @Test func theNamesFollowTheGamesAsTheyOpenAndClose() {
        #expect(open.names == ["Achaea", "Aardwolf", "Discworld"])
        open.opened("Achaea", state: .loaded)
        open.line("Aardwolf", text: "You are hungry.", isPrompt: false)
        #expect(open.names == ["Achaea", "Aardwolf", "Discworld"])
        open.closed("Aardwolf")
        #expect(open.names == ["Achaea", "Discworld"])
        open.opened("Imperian", state: .starting)
        #expect(open.names == open.games.map(\.name))
    }

    @Test func aRestoredGameTakesTheFrontOnlyWhenNoneHasIt() {
        let restored = OpenGames(appActive: false)
        restored.opened("Achaea", state: .restoring)
        restored.opened("Aardwolf", state: .restoring)
        #expect(restored.front == "Achaea")
    }

    @Test func anAppStartedInTheBackgroundSeesNothingYet() {
        let away = OpenGames(appActive: false)
        away.opened("Achaea", state: .restoring)
        away.line("Achaea", text: "Hello", isPrompt: false)
        #expect(away.game("Achaea")?.unread == 1)
    }

    @Test func theNewestTextIsNoPromptOrBlankLineThoughEachCounts() {
        open.line("Achaea", text: "Bob tells you, \"hi\"", isPrompt: false)
        open.line("Achaea", text: "<100hp>", isPrompt: true)
        open.line("Achaea", text: "  ", isPrompt: false)
        #expect(open.latestText(of: "Achaea") == "Bob tells you, \"hi\"")
        #expect(open.game("Achaea")?.unread == 3)
    }

    @Test func aLineAScriptDeletedOrChangedIsNotTheNewestTextAsItWas() {
        open.line("Achaea", text: "Bob tells you, \"hi\"", isPrompt: false, lineId: 7)
        open.lineUpdated("Achaea", lineId: 7, text: "Bob tells you, \"hello\"", isPrompt: false, deleted: false)
        #expect(open.latestText(of: "Achaea") == "Bob tells you, \"hello\"")
        // Another line's change leaves it
        open.lineUpdated("Achaea", lineId: 6, text: "Older", isPrompt: false, deleted: false)
        #expect(open.latestText(of: "Achaea") == "Bob tells you, \"hello\"")
        // A gag: what the game sent is not to show in a notification, the newest line left is
        open.line("Achaea", text: "Your password is hunter2", isPrompt: false, lineId: 8)
        open.line("Achaea", text: "<100hp>", isPrompt: true, lineId: 9)
        open.lineUpdated("Achaea", lineId: 8, text: "", isPrompt: false, deleted: true)
        #expect(open.latestText(of: "Achaea") == "Bob tells you, \"hello\"")
        // As one turned into a prompt or a blank line
        open.lineUpdated("Achaea", lineId: 7, text: " ", isPrompt: false, deleted: false)
        #expect(open.latestText(of: "Achaea") == "")
        open.line("Aardwolf", text: "Spam", isPrompt: false, lineId: 3)
        open.cleared("Aardwolf")
        #expect(open.latestText(of: "Aardwolf") == "")
        #expect(open.game("Aardwolf")?.unread == 1)
    }

    @Test func aGameStartedAgainNumbersItsLinesAfresh() {
        open.line("Achaea", text: "Bob tells you, \"hi\"", isPrompt: false, lineId: 8)
        open.opened("Achaea", state: .restoring)
        // The new instance's line 8 is another line
        open.lineUpdated("Achaea", lineId: 8, text: "", isPrompt: false, deleted: true)
        open.lineUpdated("Achaea", lineId: 8, text: "Something else", isPrompt: false, deleted: false)
        #expect(open.latestText(of: "Achaea") == "Bob tells you, \"hi\"")
    }

    // The title bar shows the games, and would be drawn again for each line
    @Test func aLineThePlayerSeesTellsNoneThatShowTheGames() {
        #expect(!told(open.games) {
            open.line("Discworld", text: "In front", isPrompt: false, lineId: 7)
            open.lineUpdated("Discworld", lineId: 7, text: "Changed", isPrompt: false, deleted: false)
            open.attention("Discworld")
            open.setFront("Discworld")
            open.connectionChanged("Discworld", connection: "")
            open.cleared("Discworld")
        })
        #expect(told(open.games) { open.line("Achaea", text: "Behind it", isPrompt: false) })
        #expect(told(open.games) { open.connectionChanged("Discworld", connection: "connected") })
    }

    // Nor is it for each line of a game behind the front one, but at once for the first and for a call for attention
    @Test func eachLineOfAGameBehindTellsOnlyThoseThatShowTheCount() {
        func title() -> [AnyHashable] { [open.gamesUncounted, open.frontUncounted, open.names, open.othersWaiting] }
        #expect(told(title()) { open.line("Achaea", text: "The first", isPrompt: false) })
        #expect(open.othersWaiting)
        #expect(!told(title()) { open.line("Achaea", text: "The second", isPrompt: false) })
        #expect(told(open.othersUnread) { open.line("Achaea", text: "The third", isPrompt: false) })
        #expect(open.othersUnread == 3)
        #expect(told(title()) { open.attention("Achaea") })
        #expect(open.gamesUncounted.map(\.attention) == [true, false, false])
        #expect(told(title()) { open.setFront("Achaea") })
        #expect(open.frontUncounted?.name == "Achaea")
        #expect(!open.othersWaiting)
        #expect(told(title()) { open.closed("Aardwolf") })
        #expect(open.gamesUncounted.map(\.name) == ["Achaea", "Discworld"])
    }

    /// Whether those that read what `reads` does are told as `of` runs
    private func told(_ reads: @autoclosure () -> Any, _ of: () -> Void) -> Bool {
        let told = Told()
        withObservationTracking {
            _ = reads()
        } onChange: {
            told.told = true
        }
        of()
        return told.told
    }

    @Test func atTheMostNoOtherOpens() {
        #expect(open.canOpenAnother)
        open.opened("Imperian", state: .starting)
        #expect(!open.canOpenAnother)
    }

    @Test func theFrontsNeighbourToTheRightTakesOverAsItClosesElseTheLeft() {
        open.setFront("Aardwolf")
        // The app tells the engine the new front
        #expect(open.closed("Aardwolf") == "Discworld")
        #expect(open.front == "Discworld")
        #expect(open.closed("Discworld") == "Achaea")
        #expect(open.front == "Achaea")
        #expect(open.closed("Achaea") == nil)
        #expect(open.front == nil)
        #expect(open.frontPosition == nil)
    }

    @Test func aGameClosedBehindLeavesTheFront() {
        #expect(open.closed("Achaea") == nil)
        #expect(open.front == "Discworld")
        open.closed("Nowhere")
        #expect(open.games.count == 2)
    }

    @Test func nextAndPreviousStopAtTheEnds() {
        #expect(open.next == nil)
        #expect(open.previous?.name == "Aardwolf")
        open.setFront("Achaea")
        #expect(open.previous == nil)
        #expect(open.next?.name == "Aardwolf")
        #expect(!open.setFront("Nowhere"))
        #expect(open.front == "Achaea")
    }

    @Test func linesBehindAreUnreadUntilTheGameIsInFront() {
        open.line("Achaea", text: "A tell", isPrompt: false)
        open.line("Achaea", text: "Another", isPrompt: false)
        open.line("Discworld", text: "In front", isPrompt: false)
        #expect(open.game("Achaea")?.unread == 2)
        #expect(open.latestText(of: "Achaea") == "Another")
        #expect(open.game("Discworld")?.unread == 0)
        #expect(open.othersUnread == 2)
        #expect(open.othersWaiting)
        open.setFront("Achaea")
        #expect(open.game("Achaea")?.unread == 0)
        #expect(!open.othersWaiting)
    }

    @Test func whileTheAppIsAwayTheFrontGamesLinesAreUnreadToo() {
        open.appActive = false
        open.line("Discworld", text: "While away", isPrompt: false)
        open.attention("Discworld")
        #expect(open.game("Discworld")?.unread == 1)
        #expect(open.game("Discworld")?.attention == true)
        // Not others': the front's own does not light the switcher's dot
        #expect(!open.othersWaiting)
        open.appActive = true
        #expect(open.game("Discworld")?.unread == 0)
        #expect(open.game("Discworld")?.attention == false)
    }

    @Test func attentionBehindIsKeptUntilSeen() {
        open.attention("Discworld")
        #expect(open.game("Discworld")?.attention == false)
        open.attention("Aardwolf")
        #expect(open.game("Aardwolf")?.attention == true)
        #expect(open.othersWaiting)
        #expect(open.othersUnread == 0)
        open.setFront("Aardwolf")
        #expect(open.game("Aardwolf")?.attention == false)
    }

    @Test func aGamesConnectionAndStateAreKept() {
        open.connectionChanged("Achaea", connection: "connected")
        open.stateChanged("Achaea", state: .closing)
        #expect(open.game("Achaea")?.connection == "connected")
        #expect(open.game("Achaea")?.state == .closing)
    }

    // From the last status alone, as the app reads a game it has no session for
    @Test func aGameIsLiveFromItsStatusOnlyWhileConnectedOrOnTheWay() {
        func live() -> Bool? { open.game("Achaea").map { ConnectionState(openGame: $0).live } }
        #expect(live() == false, "no connection status yet")
        open.connectionChanged("Achaea", connection: "connecting fake.example:23")
        #expect(live() == true)
        open.connectionChanged("Achaea", connection: "connected")
        #expect(live() == true)
        open.connectionChanged("Achaea", connection: "disconnected")
        #expect(live() == false)
        open.connectionChanged("Achaea", connection: "error: Connection refused")
        #expect(live() == false)
    }
}

/// Told on the test's own thread, though observation's callback says it may be another
private final class Told: @unchecked Sendable {
    var told = false
}
