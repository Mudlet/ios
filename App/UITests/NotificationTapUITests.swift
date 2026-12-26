import XCTest

/// A tap on a notification about an open game shows that game, whatever the app has up
final class NotificationTapUITests: UITestCase {
    private static let game = "Abandoned Realms"

    @MainActor
    private func openGame() -> XCUIApplication {
        let app = launch(["-notifiedGame", Self.game])
        app.tapUncovered(listedGame(app, Self.game))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 30))
        return app
    }

    /// As the app has it from iOS: `GameNotifications.tapForUITests`
    private func tapNotification() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("org.mudlet.mudlet.uitests.tap" as CFString), nil, nil, true)
    }

    /// The game's line can be typed in, so nothing is over it
    @MainActor
    private func assertGameShows(
        _ app: XCUIApplication, from place: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(
            app.textFields["Command"].wait(for: \.isHittable, toEqual: true, timeout: 10), "from \(place)", file: file,
            line: line)
    }

    @MainActor
    func testATapShowsTheGameFromTheStartScreensOwn() throws {
        let app = openGame()
        backToList(app)
        tapNotification()
        assertGameShows(app, from: "the start screen")

        backToList(app)
        app.startBar.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 10))
        tapNotification()
        assertGameShows(app, from: "Settings")

        backToList(app)
        app.startBar.buttons["Help and about"].tap()
        XCTAssertTrue(app.navigationBars["Help and about"].waitForExistence(timeout: 10))
        tapNotification()
        assertGameShows(app, from: "Help and about")
        screenshot(app, named: "notification-tap-from-help")

        // Each can be opened again: nothing of it was left behind
        backToList(app)
        app.startBar.buttons["Help and about"].tap()
        XCTAssertTrue(app.navigationBars["Help and about"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testATapClosesAGamesEditorOnlyWithNothingTypedInIt() throws {
        let app = openGame()
        backToList(app)
        let name = app.textFields["Name"]
        addAGame(app)
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        tapNotification()
        assertGameShows(app, from: "a new game's editor, empty")

        backToList(app)
        addAGame(app)
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        enter("Test Game", in: name)
        tapNotification()
        XCTAssertFalse(name.waitForNonExistence(timeout: 3), "what was typed stays")
        XCTAssertEqual(name.value as? String, "Test Game")
        XCTAssertTrue(
            app.staticTexts["Abandoned Realms opens when you close this."].waitForExistence(timeout: 5),
            "and says that the game waits")
        screenshot(app, named: "tapped-game-waits")
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 9))
        XCTAssertFalse(name.waitForNonExistence(timeout: 3), "and is not taken away as it is typed again")
        app.buttons["Cancel"].tap()
        assertGameShows(app, from: "the editor closed by hand, under which it was")
    }

    @MainActor
    func testATapShowsTheGameFromItsOwnSheets() throws {
        let app = openGame()
        for item in ["Settings", "Help and about", "Select text", "Game options"] {
            app.navigationBars.buttons["Game"].tap()
            tapOnceStill(app.buttons[item].firstMatch)
            XCTAssertTrue(app.textFields["Command"].wait(for: \.isHittable, toEqual: false, timeout: 10), item)
            tapNotification()
            assertGameShows(app, from: item)
        }
        app.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["Command history"].waitForExistence(timeout: 10))
        tapNotification()
        assertGameShows(app, from: "the history")
    }

    @MainActor
    func testATapKeepsAScriptsChangesNotApplied() throws {
        let app = openGame()
        let press = { (row: String) in
            let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10), row)
            button.tap()
        }
        press("Scripts of")
        press("Triggers")
        app.buttons["Add"].tap()
        // The menu's, with its symbol, and not the button that is there for Command-N alone
        tapOnceStill(
            app.buttons.matching(NSPredicate(format: "label == 'New Item' AND identifier == 'bolt'")).firstMatch)
        let asked = app.alerts.textFields.firstMatch
        XCTAssertTrue(asked.waitForExistence(timeout: 5))
        asked.typeText("Dodge")
        app.alerts.buttons["Add"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("!")
        XCTAssertTrue(app.buttons["Apply"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        tapNotification()
        assertGameShows(app, from: "a script's page")

        press("Scripts of")
        press("Triggers")
        press("Dodge")
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Apply"].wait(for: \.isEnabled, toEqual: true, timeout: 5), "the draft is kept")
    }
}
