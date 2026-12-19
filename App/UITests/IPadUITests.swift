import XCTest

/// The screens as an iPad shows them, in landscape at its regular width, each audited and photographed. Skipped on an
/// iPhone; CI runs them on its iPad simulator while IPAD_TESTS is on.
final class IPadUITests: UITestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's layout")
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    @MainActor
    func testProfileListInLandscape() throws {
        try checkScreen(named: "ipad-profile-list-landscape", ready: "Abandoned Realms")
    }

    @MainActor
    func testProfileListInLandscapeAtTheLargestTextSize() throws {
        try checkScreen(
            named: "ipad-profile-list-landscape-largest-text", arguments: Self.largestText, ready: "Abandoned Realms")
    }

    @MainActor
    func testAListedGamesDetailsInLandscape() throws {
        let app = launch()
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        screenshot(app, named: "ipad-listed-game-landscape")
        try audit(app)
        // Escape closes a sheet, as a hardware keyboard's player expects
        app.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
        XCTAssertFalse(app.buttons["Close"].waitForExistence(timeout: 3))
    }
}
