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

    // As Android's: under the version, the Mudlet the engine was built from, the commit or that it is not known, and
    // with the Qt notice how to rebuild the app with another Qt, which Qt's LGPL asks for
    @MainActor
    func testHelpAndAboutSaysWhichMudletTheEngineIsAndHowToRelinkQt() throws {
        let app = launch()
        app.buttons["Help and about"].tap()
        XCTAssertTrue(app.navigationBars["Help and about"].waitForExistence(timeout: 5))
        let built = app.staticTexts.matching(
            NSPredicate(
                format: "label BEGINSWITH 'Built from a Mudlet' OR label BEGINSWITH 'Built from Mudlet commit '")
        ).firstMatch
        XCTAssertTrue(built.waitForExistence(timeout: 5))
        // A link, whatever type XCTest gives a SwiftUI Link in a list
        let relink = app.descendants(matching: .any)["How to rebuild the app with your own Qt"].firstMatch
        scrollTo(relink, in: app)
        XCTAssertTrue(relink.exists)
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
