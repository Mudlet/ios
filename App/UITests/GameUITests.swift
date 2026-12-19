import XCTest

final class GameUITests: UITestCase {
    @MainActor
    private func openGame(_ arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments)
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        scrollTo(game, in: app)
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        return app
    }

    /// The title's element, whatever its type: its name and state are read as one
    @MainActor
    private func title(_ app: XCUIApplication, saying state: String) -> XCUIElement {
        app.navigationBars["Abandoned Realms"].descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", state)).firstMatch
    }

    @MainActor
    private func send(_ app: XCUIApplication, _ line: String) {
        let input = app.textFields["Command"].exists ? app.textFields["Command"] : app.secureTextFields["Password"]
        input.tap()
        input.typeText(line + "\n")
    }

    @MainActor
    func testTheGamesTextAndAnswers() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        send(app, "look")
        XCTAssertTrue(app.staticTexts["The Square"].waitForExistence(timeout: 10))
        XCTAssertTrue(title(app, saying: "Connected").exists)
        screenshot(app, named: "game-screen")
        try audit(app)
    }

    @MainActor
    func testOnAPhoneTheMapButtonAndTheMenuBringTheMapInFrontAndPutItAway() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "a phone's map in front")
        let app = openGame()
        let map = app.navigationBars.buttons["Map"]
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        let search = app.textFields["Find a room"]
        XCTAssertFalse(search.exists)
        XCTAssertFalse(map.isSelected)
        map.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(map.isSelected)
        screenshot(app, named: "game-map")
        try audit(app)
        map.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        // The game menu's item, where a hardware keyboard's menu and VoiceOver reach it too
        app.navigationBars.buttons["Game"].tap()
        app.buttons["gameMenuMap"].tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
    }

    // As Android's game screen: the title bar's scripts button, the menu's Scripts and Packages of the game, and a
    // line's Make a trigger, whose trigger opens in the script library
    @MainActor
    func testTheGameScreenOpensTheScriptsThePackagesAndATriggerFromALine() throws {
        let app = openGame()
        app.buttons["gameScripts"].tap()
        XCTAssertTrue(app.navigationBars["Scripts"].waitForExistence(timeout: 10))
        screenshot(app, named: "game-scripts")
        app.navigationBars["Scripts"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Scripts"].waitForNonExistence(timeout: 5))

        app.navigationBars.buttons["Game"].tap()
        let packages = app.buttons["Packages of Abandoned Realms"]
        XCTAssertTrue(packages.waitForExistence(timeout: 5))
        packages.tap()
        XCTAssertTrue(app.navigationBars["Packages"].waitForExistence(timeout: 10))
        app.navigationBars["Packages"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Packages"].waitForNonExistence(timeout: 5))

        app.staticTexts["Welcome to Fake MUD!"].press(forDuration: 1)
        let make = app.buttons["Make a trigger from this line"]
        XCTAssertTrue(make.waitForExistence(timeout: 5))
        make.tap()
        XCTAssertTrue(app.navigationBars["Make a Trigger"].waitForExistence(timeout: 10))
        screenshot(app, named: "game-trigger-from-line")
        try audit(app)
        app.buttons["Make Trigger"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Make a Trigger"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Scripts"].waitForExistence(timeout: 10), "the trigger made, in the library")
    }

    @MainActor
    func testOnAnIPadInLandscapeTheMapIsBesideTheTextAndTheButtonPutsItAway() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's map beside the text")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = openGame()
        let search = app.textFields["Find a room"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].isHittable)
        screenshot(app, named: "ipad-game-map-beside")
        try audit(app)
        let map = app.navigationBars.buttons["Map"]
        XCTAssertTrue(map.isSelected)
        map.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testADropShowsTheBannerAndReconnectTakesItAway() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        send(app, "quit")
        let banner = app.staticTexts["Connection to Abandoned Realms lost."]
        XCTAssertTrue(banner.waitForExistence(timeout: 10))
        screenshot(app, named: "game-screen-dropped")
        try audit(app)

        app.buttons["Reconnect"].firstMatch.tap()
        XCTAssertFalse(banner.waitForExistence(timeout: 2))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Welcome to Fake MUD!").count, 2)
    }

    @MainActor
    func testThePlayersDisconnectShowsNoBanner() throws {
        let app = openGame()
        app.buttons["Game"].tap()
        app.buttons["Disconnect"].tap()
        XCTAssertTrue(title(app, saying: "Disconnected").waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Connection to Abandoned Realms lost."].exists)
    }

    @MainActor
    func testCommandDAndCommandRDisconnectAndReconnectWithTheMenuClosed() throws {
        let app = openGame()
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(title(app, saying: "Disconnected").waitForExistence(timeout: 10))
        app.typeKey("r", modifierFlags: .command)
        XCTAssertTrue(title(app, saying: "Connected").waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Welcome to Fake MUD!").count, 2)
    }

    @MainActor
    func testScrolledBackNewLinesAreCountedAndJumpedTo() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        for _ in 0..<8 { send(app, "look") }
        app.scrollViews.firstMatch.swipeDown()
        app.scrollViews.firstMatch.swipeDown()
        send(app, "look")
        let jump = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'new lines'")).firstMatch
        XCTAssertTrue(jump.waitForExistence(timeout: 10))
        screenshot(app, named: "game-screen-scrolled-back")
        jump.tap()
        XCTAssertFalse(jump.waitForExistence(timeout: 2))
    }

    // The field would take ⌘↓ as the end of its text, before the button's shortcut saw it
    @MainActor
    func testCommandDownJumpsToTheNewestFromTheInputLine() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        for _ in 0..<8 { send(app, "look") }
        app.scrollViews.firstMatch.swipeDown()
        app.scrollViews.firstMatch.swipeDown()
        send(app, "look")
        let jump = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'new lines'")).firstMatch
        XCTAssertTrue(jump.waitForExistence(timeout: 10))
        let line = app.textFields["Command"]
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: line)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the line has the focus")
        line.typeKey(.downArrow, modifierFlags: .command)
        XCTAssertFalse(jump.waitForExistence(timeout: 2))
    }

    @MainActor
    func testTheGameScreenAtTheLargestTextSizeAndRightToLeft() throws {
        for (name, arguments) in [("largest-text", Self.largestText), ("right-to-left", Self.rightToLeft)] {
            let app = openGame(arguments)
            send(app, "Ann")
            screenshot(app, named: "game-screen-" + name)
            try audit(app)
        }
    }
}
