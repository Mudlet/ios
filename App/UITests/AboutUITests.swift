import XCTest

/// Help and about, opened from where Android opens it: the profile list's top bar, and the game menu, so help is in
/// reach from inside a game
final class AboutUITests: UITestCase {
    @MainActor
    func testHelpAndAboutOpensFromTheProfileListAndDoneClosesIt() throws {
        let app = launch()
        let open = app.buttons["Help and about"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let about = app.navigationBars["Help and about"]
        XCTAssertTrue(about.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Report a problem"].waitForExistence(timeout: 5))
        screenshot(app, named: "about-from-profiles")
        try audit(app)
        about.buttons["Done"].tap()
        XCTAssertTrue(about.waitForNonExistence(timeout: 5))
        XCTAssertTrue(open.isHittable)
    }

    @MainActor
    func testHelpAndAboutOpensFromTheGameMenuAndEscapeClosesIt() throws {
        let app = launch()
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        scrollTo(game, in: app)
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.tap()
        let welcome = app.staticTexts["Welcome to Fake MUD!"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        app.buttons["Game"].tap()
        let open = app.buttons["Help and about"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        let about = app.navigationBars["Help and about"]
        XCTAssertTrue(about.waitForExistence(timeout: 5))
        app.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
        XCTAssertTrue(about.waitForNonExistence(timeout: 5))
        XCTAssertTrue(welcome.exists)
    }

    /// Command-?, the Help menu's key, as a keyboard reaches neither the bar's button nor the menu's
    @MainActor
    func testCommandQuestionMarkOpensHelpAndAboutFromTheListAndFromAGame() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Help and about"].waitForExistence(timeout: 10))
        let about = app.navigationBars["Help and about"]
        app.typeKey("?", modifierFlags: .command)
        XCTAssertTrue(about.waitForExistence(timeout: 5))
        app.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
        XCTAssertTrue(about.waitForNonExistence(timeout: 5))

        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        scrollTo(game, in: app)
        game.tap()
        let welcome = app.staticTexts["Welcome to Fake MUD!"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        app.typeKey("?", modifierFlags: .command)
        XCTAssertTrue(about.waitForExistence(timeout: 5))
        app.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
        XCTAssertTrue(about.waitForNonExistence(timeout: 5))
        XCTAssertTrue(welcome.exists)
    }
}
