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
}
