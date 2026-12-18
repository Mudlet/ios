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
        for _ in 0..<20 where !showHidden.isHittable { app.swipeUp() }
        showHidden.tap()
        XCTAssertTrue(app.buttons["Show fewer games"].waitForExistence(timeout: 5))
        screenshot(app, named: "profile-list-hidden-game")
        try app.performAccessibilityAudit()

        game.swipeLeft()
        app.buttons["Show"].tap()
        XCTAssertFalse(showHidden.waitForExistence(timeout: 2))

        app.terminate()
        app.launchArguments.removeAll { $0 == "-resetForUITests" }
        app.launch()
        XCTAssertTrue(game.waitForExistence(timeout: 10))
    }

    @MainActor
    func testAHiddenGameStaysHiddenAfterARestart() throws {
        let app = launch()
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.swipeLeft()
        app.buttons["Hide"].tap()

        app.terminate()
        app.launchArguments.removeAll { $0 == "-resetForUITests" }
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        XCTAssertFalse(game.waitForExistence(timeout: 2))
    }
}
