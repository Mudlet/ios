import MudletCore
import Testing

// The games open at once: which is in front as they open and close, moving between them, and what each showed while
// the player looked elsewhere
@MainActor @Suite struct OpenGamesTests {
    let open = OpenGames()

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

    @Test func atTheMostNoOtherOpens() {
        #expect(open.canOpenAnother)
        open.opened("Imperian", state: .starting)
        #expect(!open.canOpenAnother)
    }

    @Test func theFrontsNeighbourToTheRightTakesOverAsItClosesElseTheLeft() {
        open.setFront("Aardwolf")
        open.closed("Aardwolf")
        #expect(open.front == "Discworld")
        open.closed("Discworld")
        #expect(open.front == "Achaea")
        open.closed("Achaea")
        #expect(open.front == nil)
        #expect(open.frontPosition == nil)
    }

    @Test func aGameClosedBehindLeavesTheFront() {
        open.closed("Achaea")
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
        open.line("Achaea", text: "A tell")
        open.line("Achaea", text: "Another")
        open.line("Discworld", text: "In front")
        #expect(open.game("Achaea")?.unread == 2)
        #expect(open.game("Achaea")?.latestText == "Another")
        #expect(open.game("Discworld")?.unread == 0)
        #expect(open.othersUnread == 2)
        #expect(open.othersWaiting)
        open.setFront("Achaea")
        #expect(open.game("Achaea")?.unread == 0)
        #expect(!open.othersWaiting)
    }

    @Test func whileTheAppIsAwayTheFrontGamesLinesAreUnreadToo() {
        open.appActive = false
        open.line("Discworld", text: "While away")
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
}
