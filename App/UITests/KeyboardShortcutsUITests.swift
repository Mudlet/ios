import XCTest

/// The game screen's keyboard shortcuts, pressed on a hardware keyboard, against the fake engine: desktop Mudlet's
/// macOS keys, as Android's KeyboardShortcutsTest has its own
final class KeyboardShortcutsUITests: UITestCase {
    @MainActor
    private func openGame() -> XCUIApplication {
        let app = launch()
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        scrollTo(game, in: app)
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func input(_ app: XCUIApplication) -> XCUIElement {
        app.textFields["Command"].exists ? app.textFields["Command"] : app.secureTextFields["Password"]
    }

    @MainActor
    private func send(_ app: XCUIApplication, _ line: String) {
        let field = input(app)
        field.tap()
        field.typeText(line + "\n")
    }

    /// The title's element, whatever its type: its name and state are read as one
    @MainActor
    private func title(_ app: XCUIApplication, saying state: String) -> XCUIElement {
        app.navigationBars.firstMatch.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", state)).firstMatch
    }

    @MainActor
    func testTheGameScreensShortcutsAreDesktopMudletsMacKeys() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        XCTAssertTrue(app.textFields["Command"].waitForExistence(timeout: 10))

        input(app).tap()
        app.pressKey("f", modifierFlags: .command)
        XCTAssertTrue(app.textFields["Search the game's text"].waitForExistence(timeout: 5), "Command+F searches")

        input(app).tap()
        app.pressKey("r", modifierFlags: .control)
        XCTAssertTrue(app.navigationBars["Command history"].waitForExistence(timeout: 5), "Control+R is the history")
        app.buttons["Close the history"].tap()

        input(app).tap()
        app.pressKey("d", modifierFlags: .command)
        XCTAssertTrue(title(app, saying: "Disconnected").waitForExistence(timeout: 10), "Command+D disconnects")
        app.pressKey("r", modifierFlags: .command)
        XCTAssertTrue(title(app, saying: "Connected").waitForExistence(timeout: 10), "Command+R reconnects")
        XCTAssertEqual(app.staticTexts.matching(identifier: "Welcome to Fake MUD!").count, 2)
    }
}
