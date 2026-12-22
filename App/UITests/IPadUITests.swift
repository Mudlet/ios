import XCTest

/// The screens as an iPad shows them, in landscape at its regular width, each audited and photographed. Skipped on an
/// iPhone; CI runs them on its iPad simulator while IPAD_TESTS is on.
final class IPadUITests: UITestCase {
    // UIDevice and XCUIDevice are the main actor's, which setUp and tearDown are not
    @MainActor
    private func landscapeOnAnIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's layout")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in
            XCUIDevice.shared.orientation = .portrait
        }
    }

    @MainActor
    func testProfileListInLandscape() throws {
        try landscapeOnAnIPad()
        try checkScreen(named: "ipad-profile-list-landscape", ready: "Abandoned Realms")
    }

    @MainActor
    func testProfileListInLandscapeAtTheLargestTextSize() throws {
        try landscapeOnAnIPad()
        try checkScreen(
            named: "ipad-profile-list-landscape-largest-text", arguments: Self.largestText, ready: "Abandoned Realms")
    }

    /// Upright, the list is over part of the place a game goes to
    @MainActor
    func testTheListLeavesTheHintToPickAGameInView() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's layout")
        for (name, arguments) in [("", [String]()), ("-largest-text", Self.largestText)] {
            let app = launch(arguments)
            let list = app.navigationBars["Profiles"]
            XCTAssertTrue(list.waitForExistence(timeout: 30))
            let hint = app.staticTexts["Pick a game to play it, or add one."]
            XCTAssertTrue(hint.waitForExistence(timeout: 10))
            screenshot(app, named: "ipad-profile-list" + name)
            XCTAssertGreaterThanOrEqual(hint.frame.minX, list.frame.maxX)
            XCTAssertLessThanOrEqual(hint.frame.maxX, app.frame.maxX)
        }
    }

    /// Upright, there is room for the list or a game's text, not both
    @MainActor
    func testProbeListStays() throws { try gameOpened(["-probeListStays", "YES"]) }

    @MainActor
    func testAGameOpenedPutsTheListAway() throws { try gameOpened([]) }

    @MainActor
    private func gameOpened(_ arguments: [String]) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's layout")
        let app = launch(arguments)
        let add = app.buttons["Add a game"]
        XCTAssertTrue(add.waitForExistence(timeout: 30))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        XCTAssertTrue(add.waitForNonExistence(timeout: 5), "the game has the screen")
    }

    @MainActor
    func testAListedGamesDetailsInLandscape() throws {
        try landscapeOnAnIPad()
        let app = launch()
        // A row's own tap connects; its details are its About button's
        let about = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'About Abandoned Realms'")).firstMatch
        XCTAssertTrue(about.waitForExistence(timeout: 10))
        about.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        screenshot(app, named: "ipad-listed-game-landscape")
        try audit(app)
        // Escape closes a sheet, as a hardware keyboard's player expects
        app.pressKey(.escape)
        XCTAssertTrue(app.buttons["Close"].waitForNonExistence(timeout: 5))
    }
}
