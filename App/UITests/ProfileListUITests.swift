import XCTest

final class ProfileListUITests: UITestCase {
    @MainActor
    func testAGameIsHiddenBySwipeAndShownAgain() throws {
        let app = launch()
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(game.waitForExistence(timeout: 10))

        game.swipeLeft()
        app.buttons["Hide"].tap()
        XCTAssertFalse(game.waitForExistence(timeout: 2))

        let showHidden = app.buttons["Show 1 hidden game"]
        scrollTo(showHidden, in: app)
        showHidden.tap()
        XCTAssertTrue(app.buttons["Show fewer games"].waitForExistence(timeout: 5))
        screenshot(app, named: "profile-list-hidden-game")
        try audit(app)

        scrollTo(game, in: app)
        game.swipeLeft()
        app.buttons["Show"].tap()
        XCTAssertFalse(showHidden.waitForExistence(timeout: 2))

        relaunchKeepingState(app)
        XCTAssertTrue(game.waitForExistence(timeout: 10))
    }

    @MainActor
    func testAHiddenGameStaysHiddenAfterARestart() throws {
        let app = launch()
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.swipeLeft()
        app.buttons["Hide"].tap()

        relaunchKeepingState(app)
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        XCTAssertFalse(game.waitForExistence(timeout: 2))
    }

    // The way a trackpad or mouse reaches it, by a right click, which a long press stands in for here
    @MainActor
    func testAGameIsHiddenAndShownFromItsContextMenu() throws {
        let app = launch()
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.press(forDuration: 1.5)
        let hide = app.buttons["Hide"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        hide.tap()
        XCTAssertFalse(game.waitForExistence(timeout: 2))

        let showHidden = app.buttons["Show 1 hidden game"]
        scrollTo(showHidden, in: app)
        showHidden.tap()
        scrollTo(game, in: app)
        game.press(forDuration: 1.5)
        let show = app.buttons["Show"]
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        show.tap()
        XCTAssertFalse(showHidden.waitForExistence(timeout: 2))
    }

    // A hardware keyboard: Tab into the list, the arrows past the first game, Return opens the one focused
    @MainActor
    func testTheArrowKeysWalkTheGamesAndReturnOpensOne() throws {
        // An iPhone moves no keyboard focus without Full Keyboard Access
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch()
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        app.typeKey(XCUIKeyboardKey.tab, modifierFlags: [])
        app.typeKey(XCUIKeyboardKey.downArrow, modifierFlags: [])
        app.typeKey(XCUIKeyboardKey.downArrow, modifierFlags: [])
        app.typeKey(XCUIKeyboardKey.return, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Abandoned Realms"].exists)
    }
}
