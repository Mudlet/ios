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
    func testTheListsTitleIsWholeAndTheBarsMenuHasImportAndHelp() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's layout")
        let app = launch()
        let bar = app.navigationBars["Profiles"]
        let title = bar.staticTexts["Profiles"]
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        // Some 71 points whole; "P…" took 30 (run 51209245096)
        XCTAssertGreaterThan(title.frame.width, 60, "the title is cut")
        screenshot(app, named: "ipad-profile-list")
        try audit(app)
        bar.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Import a profile"].waitForExistence(timeout: 5))
        app.buttons["Help and about"].tap()
        XCTAssertTrue(app.navigationBars["Help and about"].waitForExistence(timeout: 5))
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

    @MainActor
    func testAnUprightIPadGivesAGameTheScreen() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's layout")
        openAndCloseAGame()
    }

    @MainActor
    func testAnIPadHeldSidewaysGivesAGameTheScreen() throws {
        try landscapeOnAnIPad()
        openAndCloseAGame()
    }

    /// The list goes as a game is picked, and is back from its button and once the game is closed
    @MainActor
    private func openAndCloseAGame() {
        let app = launch()
        let add = app.buttons["Add a game"]
        XCTAssertTrue(add.waitForExistence(timeout: 30))
        // In the list: the title of the game under it begins with the name too
        let game = app.collectionViews.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")
        ).firstMatch
        game.tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        XCTAssertTrue(add.waitForNonExistence(timeout: 5), "the list is still over the game")
        screenshot(app, named: "ipad-game-has-the-screen")

        app.buttons["Show Sidebar"].firstMatch.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        game.tap()
        XCTAssertTrue(add.waitForNonExistence(timeout: 5), "the list is still over the game picked again")

        app.buttons["Game"].tap()
        app.buttons["Games…"].tap()
        let close = app.buttons["Close Abandoned Realms"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        let confirm = app.buttons["Close game"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 10), "no list with no game open")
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

    @MainActor
    func testAScriptItemOpensBesideTheLibrary() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's layout")
        let app = launch(["-uiTestScreen", "scripts"])
        XCTAssertTrue(app.staticTexts["Pick an item to edit it."].waitForExistence(timeout: 30))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Triggers'")).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Combat'")).firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You hit'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertFalse(row.isSelected)
        row.tap()
        let page = app.navigationBars["You hit"]
        XCTAssertTrue(page.waitForExistence(timeout: 5), "its page")
        XCTAssertTrue(row.isHittable, "the library beside it")
        XCTAssertTrue(row.isSelected)
        screenshot(app, named: "ipad-script-item-beside")
        try audit(app, waiving: true)
        // Deleted from its row, its page closes with it; Undo gives the row back
        row.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        // The library goes back to its top without closing the item, and what is opened there takes its place
        app.navigationBars["Combat"].buttons.element(boundBy: 0).tap()
        app.navigationBars["Triggers"].buttons.element(boundBy: 0).tap()
        let variables = app.buttons["Variables"]
        XCTAssertTrue(variables.waitForExistence(timeout: 5))
        XCTAssertTrue(page.exists)
        variables.tap()
        XCTAssertTrue(app.navigationBars["Variables"].waitForExistence(timeout: 5))
        XCTAssertFalse(page.exists)
        XCTAssertTrue(variables.isSelected)
    }
}
