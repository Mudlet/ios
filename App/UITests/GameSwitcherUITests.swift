import XCTest

/// Several games open against the fake engine (Android's `GameSwitcherTest` and `GameSwipeTest`): the title's reading,
/// its swipe, the switcher it shows and the keyboard's switches.
final class GameSwitcherUITests: UITestCase {
    private static let games = ["Abandoned Realms", "Achaea", "3Kingdoms"]

    /// Opens each game from the profile list's More games in turn, the last in front
    @MainActor
    private func openGames(_ names: [String] = games, _ arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments)
        for (i, name) in names.enumerated() {
            if i > 0 { backToList(app) }
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            scrollTo(row, in: app)
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            XCTAssertTrue(title(app, name, place: i + 1, of: i + 1).waitForExistence(timeout: 10))
        }
        return app
    }

    /// The game title as VoiceOver reads it, connected
    @MainActor
    private func title(_ app: XCUIApplication, _ name: String, place: Int, of count: Int) -> XCUIElement {
        app.buttons["\(name), Connected, game \(place) of \(count)"]
    }

    /// The title reads that game, and no other game's title shows
    @MainActor
    private func showing(_ app: XCUIApplication, _ name: String, place: Int, of count: Int = 3) {
        XCTAssertTrue(title(app, name, place: place, of: count).waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS ', game '")).count, 1)
    }

    /// A game's row in the switcher, read as its name and state, then what it has unseen
    @MainActor
    private func row(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        // Not the title, which reads the same and then its place, nor the profile list's row beside the game on an
        // iPad, hence the switcher's list
        switcher(app).buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@ AND NOT label CONTAINS ', game '", "\(name), Connected")
        ).firstMatch
    }

    /// The switcher's own list, apart from the profile list's open games
    @MainActor
    private func switcher(_ app: XCUIApplication) -> XCUIElement {
        app.collectionViews["gameSwitcher"]
    }

    @MainActor
    private func swipeTitle(_ app: XCUIApplication, left: Bool) {
        let title = app.buttons.matching(NSPredicate(format: "label CONTAINS ', game '")).firstMatch
        if left { title.swipeLeft() } else { title.swipeRight() }
    }

    @MainActor
    func testASwipeOnTheTitleBringsTheGameBeside_andGoesNoFurtherThanTheEnds() throws {
        let app = openGames()
        // No game after the last
        swipeTitle(app, left: true)
        showing(app, "3Kingdoms", place: 3)
        swipeTitle(app, left: false)
        showing(app, "Achaea", place: 2)
        swipeTitle(app, left: false)
        showing(app, "Abandoned Realms", place: 1)
        // No game before the first
        swipeTitle(app, left: false)
        showing(app, "Abandoned Realms", place: 1)
        swipeTitle(app, left: true)
        showing(app, "Achaea", place: 2)
        // The game swiped to has the console
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].exists)
    }

    @MainActor
    func testRightToLeftASwipeTowardTheStartBringsTheNextGame() throws {
        let app = openGames(Self.games, Self.rightToLeft)
        // The line's start is on the right: a swipe to the left goes back
        swipeTitle(app, left: true)
        showing(app, "Achaea", place: 2)
        swipeTitle(app, left: false)
        showing(app, "3Kingdoms", place: 3)
        swipeTitle(app, left: false)
        showing(app, "3Kingdoms", place: 3)
        screenshot(app, named: "game-title-right-to-left")
    }

    @MainActor
    func testTheTitleAndGamesShowTheSwitcher_whichSwitches_closes_andOpensAnother() throws {
        let app = openGames()
        title(app, "3Kingdoms", place: 3, of: 3).tap()
        let sheet = app.navigationBars["Open games"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        XCTAssertTrue(row(app, "3Kingdoms").isSelected)

        row(app, "Abandoned Realms").tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))
        showing(app, "Abandoned Realms", place: 1)

        app.buttons["Game"].tap()
        app.buttons["Games…"].tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        // Connected, so the switcher asks first
        switcher(app).buttons["Close Achaea"].tap()
        let close = app.buttons["Close game"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(row(app, "Achaea").waitForNonExistence(timeout: 10))

        // The game in front closed: the one to its right takes over, and the switcher stays
        switcher(app).buttons["Close Abandoned Realms"].tap()
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(row(app, "Abandoned Realms").waitForNonExistence(timeout: 10))
        XCTAssertTrue(sheet.exists)
        XCTAssertTrue(row(app, "3Kingdoms").isSelected)

        app.buttons["Open another game"].tap()
        XCTAssertTrue(app.navigationBars["Profiles"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testNoMoreThanFourOpen() throws {
        let app = openGames(Self.games + ["3Scapes"])
        app.buttons.matching(NSPredicate(format: "label CONTAINS ', game '")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Open games"].waitForExistence(timeout: 10))
        let openAnother = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Open another game'")).firstMatch
        scrollTo(openAnother, in: app)
        XCTAssertFalse(openAnother.isEnabled)
    }

    @MainActor
    func testControlTabAndCommandDigitsSwitch_withoutGoingRound() throws {
        let app = openGames()
        app.typeKey(.tab, modifierFlags: .control)
        showing(app, "3Kingdoms", place: 3)
        app.typeKey(.tab, modifierFlags: [.control, .shift])
        showing(app, "Achaea", place: 2)
        app.typeKey(.tab, modifierFlags: [.control, .shift])
        showing(app, "Abandoned Realms", place: 1)
        app.typeKey(.tab, modifierFlags: [.control, .shift])
        showing(app, "Abandoned Realms", place: 1)
        app.typeKey(.tab, modifierFlags: .control)
        showing(app, "Achaea", place: 2)
        app.typeKey("3", modifierFlags: .command)
        showing(app, "3Kingdoms", place: 3)
        app.typeKey("1", modifierFlags: .command)
        showing(app, "Abandoned Realms", place: 1)
    }
}
