import XCTest

/// The screens as an iPad shows them, in landscape at its regular width, each audited and photographed. Skipped on an
/// iPhone; CI runs them where a run on `main` has its turn on an iPad.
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
    func testTheStartScreensTitlesAreWhole() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's layout")
        for (name, arguments) in [("", [String]()), ("-largest-text", Self.largestText)] {
            let app = launch(arguments)
            // Whole as a newcomer has it, with no Back beside it. The bar holds each title twice, one in the other
            let find = app.navigationBars["Find a game"].staticTexts["Find a game"].firstMatch
            XCTAssertTrue(find.waitForExistence(timeout: 30))
            let whole = find.frame.width
            XCTAssertGreaterThan(whole, 80, "the title is cut")
            screenshot(app, named: "ipad-find-a-game-newcomer" + name)
            app.tapUncovered(listedGame(app, "Abandoned Realms"))
            XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
            backToList(app)
            let mine = app.navigationBars["My games"].staticTexts["My games"].firstMatch
            XCTAssertTrue(mine.waitForExistence(timeout: 10))
            XCTAssertGreaterThan(mine.frame.width, 70, "the title is cut")
            screenshot(app, named: "ipad-start-screen" + name)
            try audit(app)
            let entry = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Find a game'")).firstMatch
            scrollTo(entry, in: app)
            entry.tap()
            XCTAssertTrue(app.navigationBars["Find a game"].buttons["Back"].waitForExistence(timeout: 5))
            XCTAssertEqual(find.frame.width, whole, accuracy: 1, "the title is cut beside Back")
            screenshot(app, named: "ipad-find-a-game" + name)
            try audit(app)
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

    /// A form sheet is 580 points wide and 650 high, a third of an editor's rows
    @MainActor
    func testAnEditorAndAListedGameAreInSheetsAsLargeAsAPage() throws {
        try landscapeOnAnIPad()
        let app = launch()
        app.buttons["About Abandoned Realms"].firstMatch.tap()
        for (name, close) in [("Abandoned Realms", "Close"), ("New game", "Cancel")] {
            if name == "New game" { app.buttons["Add a game"].firstMatch.tap() }
            let bar = app.navigationBars[name]
            XCTAssertTrue(bar.waitForExistence(timeout: 10), name)
            screenshot(app, named: "ipad-sheet-" + name)
            XCTAssertGreaterThan(bar.frame.width, 600, name)
            app.buttons[close].firstMatch.tap()
            XCTAssertTrue(bar.waitForNonExistence(timeout: 10), name)
        }
    }

    /// What is typed in the editor is there after the iPad is turned, and back
    @MainActor
    func testTheEditorKeepsWhatIsTypedAsTheIPadTurns() throws {
        try landscapeOnAnIPad()
        let app = launch()
        addAGame(app)
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Half typed")
        for turned in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = turned
            waitForText("Half typed", in: name)
            screenshot(app, named: "ipad-editor-turned-\(turned.rawValue)")
        }
    }

    @MainActor
    func testThePackagesKeepToAReadableWidth() throws {
        try landscapeOnAnIPad()
        let app = launch(["-uiTestScreen", "packages"])
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Generic Mapper'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        screenshot(app, named: "ipad-packages")
        XCTAssertLessThanOrEqual(row.frame.width, 680)
        row.tap()
        let remove = app.cells.containing(.button, identifier: "Remove").firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        screenshot(app, named: "ipad-package-details")
        XCTAssertLessThanOrEqual(remove.frame.width, 680)
    }

    /// Upright, the list is over part of the place a game goes to
    @MainActor
    func testTheListLeavesTheHintToPickAGameInView() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's layout")
        for (name, arguments) in [("", [String]()), ("-largest-text", Self.largestText)] {
            let app = launch(arguments)
            let list = app.startBar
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
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        let help = app.buttons["Help and about"]
        XCTAssertTrue(help.waitForNonExistence(timeout: 5), "the list is still over the game")
        screenshot(app, named: "ipad-game-has-the-screen")

        app.buttons["Show Sidebar"].firstMatch.tap()
        XCTAssertTrue(help.waitForExistence(timeout: 5))
        profileRow(app, "Abandoned Realms").tap()
        XCTAssertTrue(help.waitForNonExistence(timeout: 5), "the list is still over the game picked again")

        app.buttons["Game"].tap()
        app.buttons["Games…"].tap()
        let close = app.buttons["Close Abandoned Realms"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        let confirm = app.buttons["Close game"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(help.waitForExistence(timeout: 10), "no list with no game open")
    }

    /// Beside a game that binds Help's key, the key is the game's with the focus in it, and Help's with it in the list
    @MainActor
    func testHelpsKeyIsTheGamesOnlyWithTheFocusInIt() throws {
        try landscapeOnAnIPad()
        let app = launch(["-uiTestScreen", "startBindsHelpsKey"])
        profileRow(app, "Fake").tap()
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        app.pressHelpKey()
        XCTAssertTrue(app.staticTexts["bow"].waitForExistence(timeout: 10), "the binding's command")
        let about = app.navigationBars["Help and about"]
        XCTAssertFalse(about.exists)

        app.buttons["Show Sidebar"].firstMatch.tap()
        XCTAssertTrue(app.startBar.waitForExistence(timeout: 5))
        let find = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Find a game'")).firstMatch
        scrollTo(find, in: app)
        find.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        app.pressHelpKey()
        XCTAssertTrue(about.waitForExistence(timeout: 5))
    }

    @MainActor
    func testAListedGamesDetailsInLandscape() throws {
        try landscapeOnAnIPad()
        let app = launch()
        // A row's own tap connects; its details are its About button's
        let about = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'About Abandoned Realms'")).firstMatch
        scrollTo(about, in: app)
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
