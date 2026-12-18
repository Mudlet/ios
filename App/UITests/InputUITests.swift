import XCTest

/// The input line's history, the command history sheet, pinned commands, Tab completion and the movement pad, on the
/// game screen against the fake engine
final class InputUITests: UITestCase {
    @MainActor
    private func openGame(_ arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments)
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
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

    // The field's value is its text once the update reaches it
    @MainActor
    private func showsLine(_ app: XCUIApplication, _ line: String) -> Bool {
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", line), object: input(app))
        return XCTWaiter().wait(for: [shown], timeout: 5) == .completed
    }

    // Each issue the audit finds is logged with its element, which its own message does not name
    @MainActor
    private func audit(_ app: XCUIApplication) throws {
        try app.performAccessibilityAudit { issue in
            print("audit: \(issue.compactDescription): \(issue.element?.debugDescription ?? "no element")")
            return false
        }
    }

    @MainActor
    private func logIn(_ app: XCUIApplication) {
        send(app, "Ann")
        send(app, "secret")
        XCTAssertTrue(app.textFields["Command"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testTheUpAndDownButtonsStepThroughTheHistory() throws {
        let app = openGame()
        logIn(app)
        send(app, "look")
        send(app, "score")
        app.buttons["Previous command"].tap()
        XCTAssertTrue(showsLine(app, "score"), "the field holds \(input(app).value ?? "nothing")")
        app.buttons["Previous command"].tap()
        XCTAssertTrue(showsLine(app, "look"), "the field holds \(input(app).value ?? "nothing")")
        app.buttons["Next command"].tap()
        app.buttons["Next command"].tap()
        XCTAssertFalse(app.buttons["Next command"].isEnabled, "back on the line being typed")
    }

    @MainActor
    func testTabCompletionSaysWhenNothingCompletes() throws {
        let app = openGame()
        logIn(app)
        input(app).typeText("zzz")
        app.buttons["Complete the word"].tap()
        XCTAssertTrue(app.staticTexts["No completion"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAPickedCommandGoesOnTheLineAndAPinnedOneIsAButton() throws {
        let app = openGame()
        logIn(app)
        send(app, "look")
        app.buttons["History"].tap()
        let row = app.buttons["look"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        screenshot(app, named: "history-sheet")
        try audit(app)

        row.press(forDuration: 1)
        app.buttons["Pin look"].tap()
        XCTAssertTrue(app.staticTexts["Pinned"].waitForExistence(timeout: 5))
        app.buttons["look"].firstMatch.tap()
        XCTAssertTrue(showsLine(app, "look"), "a row's text puts its command on the line")
        XCTAssertFalse(app.navigationBars["Command history"].exists)

        let pinned = app.buttons["Pinned: look"]
        XCTAssertTrue(pinned.waitForExistence(timeout: 5))
        screenshot(app, named: "quick-bar")
        pinned.tap()
        XCTAssertGreaterThan(app.staticTexts.matching(identifier: "The Square").count, 1, "the pin sends at once")
    }

    @MainActor
    func testTheMovementPadWalks() throws {
        let app = openGame()
        logIn(app)
        // Down, so the keyboard leaves the pad room
        app.swipeDown()
        let pad = app.otherElements["movementPad"]
        guard pad.waitForExistence(timeout: 5) else {
            throw XCTSkip("The pad does not show with a hardware keyboard, which this simulator has attached")
        }
        screenshot(app, named: "movement-pad-swipe")
        try audit(app)
        app.buttons["Movement pad design"].tap()
        app.buttons["Classic"].tap()
        app.buttons["Go north"].tap()
        screenshot(app, named: "movement-pad-classic")
        app.buttons["Previous command"].tap()
        XCTAssertTrue(showsLine(app, "n"), "the pad's word is sent as if typed")
    }

    @MainActor
    func testTheInputAreaAtTheLargestTextSizeAndRightToLeft() throws {
        for (name, arguments) in [("largest-text", Self.largestText), ("right-to-left", Self.rightToLeft)] {
            let app = openGame(arguments)
            logIn(app)
            send(app, "look")
            app.buttons["History"].tap()
            XCTAssertTrue(app.navigationBars["Command history"].waitForExistence(timeout: 10))
            screenshot(app, named: "history-sheet-" + name)
            try audit(app)
        }
    }
}
