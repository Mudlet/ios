import XCTest

/// The lists whose rows have buttons of their own, walked on an iPad with a hardware keyboard's arrows and Return alone
/// (`ReachedByKeys`). XCTest does not tell which button has the focus, so each asks for what Return did.
final class KeyboardListsUITests: UITestCase {
    @MainActor
    private func openScreen(_ name: String, _ arguments: [String] = []) throws -> XCUIApplication {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        return launch(["-uiTestScreen", name] + Self.lastingKeyboard + arguments)
    }

    /// Goes down a row and presses Return, until that did what is asked for, a few times at most
    @MainActor
    private func goDown(
        _ app: XCUIApplication, until done: () -> Bool, _ what: String, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for _ in 0..<8 {
            app.pressKey(.downArrow)
            app.pressKey(.return)
            if done() { return }
        }
        XCTFail(what, file: file, line: line)
    }

    @MainActor
    private func button(_ app: XCUIApplication, _ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    @MainActor
    func testTheWorkbenchsRows() throws {
        let app = try openScreen("scriptsWorkbench")
        XCTAssertTrue(button(app, "Combat").waitForExistence(timeout: 30))
        let inside = button(app, "You hit")
        goDown(app, until: { inside.waitForExistence(timeout: 2) }, "Return opens a folder in place")
        screenshot(app, named: "keyboard-workbench")
    }

    @MainActor
    func testOnePagesRows() throws {
        let app = try openScreen("scriptsOnePage")
        XCTAssertTrue(button(app, "You hit").waitForExistence(timeout: 30))
        let name = app.textFields["Name"]
        goDown(app, until: { name.waitForExistence(timeout: 2) }, "Return unfolds an item")
        screenshot(app, named: "keyboard-one-page")
    }

    // Beside the library, where a row is no link that the list would walk by itself
    @MainActor
    func testAnItemsRowBesideItsPage() throws {
        let app = try openScreen("scripts")
        XCTAssertTrue(app.staticTexts["Pick an item to edit it."].waitForExistence(timeout: 30))
        button(app, "Triggers").tap()
        button(app, "Combat").tap()
        XCTAssertTrue(button(app, "You hit").waitForExistence(timeout: 5))
        let page = app.navigationBars["You hit"]
        goDown(app, until: { page.waitForExistence(timeout: 2) }, "Return opens the item's page")
        screenshot(app, named: "keyboard-scripts-beside")
    }

    @MainActor
    func testTheFontsRows() throws {
        let app = try openScreen("fontList")
        let device = button(app, "Device default")
        XCTAssertTrue(device.waitForExistence(timeout: 30))
        XCTAssertTrue(device.isSelected)
        goDown(app, until: { !device.isSelected }, "Return picks another font")
        screenshot(app, named: "keyboard-fonts")
    }

    @MainActor
    func testTheRoomsFound() throws {
        let app = try openScreen("mapDrawn")
        let search = app.textFields["Find a room"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.tap()
        search.typeText("a\n")
        let close = app.buttons["Close the rooms found"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        screenshot(app, named: "keyboard-rooms-found")
        let card = app.buttons["Close the room"].firstMatch
        goDown(app, until: { card.waitForExistence(timeout: 2) }, "Return shows the room found")
    }

    @MainActor
    private func openSentGame() throws -> XCUIApplication {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(Self.lastingKeyboard)
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        for answer in ["Ann\n", "secret\n", "look\n"] {
            let line = app.textFields["Command"]
            let field = line.waitForExistence(timeout: 3) ? line : app.secureTextFields["Password"]
            field.tap()
            field.typeText(answer)
        }
        XCTAssertTrue(app.staticTexts["The Square"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    func testTheHistorysCommands() throws {
        let app = try openSentGame()
        app.buttons["History"].tap()
        let history = app.navigationBars["Command history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        goDown(app, until: { history.waitForNonExistence(timeout: 2) }, "Return puts a command on the line")
        XCTAssertNotEqual(app.textFields["Command"].value as? String, "Command", "the line has it")
        screenshot(app, named: "keyboard-history")
    }

    // The row's small button, beside its main one
    @MainActor
    func testTheHistorysSend() throws {
        let app = try openSentGame()
        app.buttons["History"].tap()
        let history = app.navigationBars["Command history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        app.pressKey(.downArrow)
        app.pressKey(.rightArrow)
        app.pressKey(.return)
        XCTAssertTrue(history.waitForNonExistence(timeout: 5), "Return presses a button of the row")
        XCTAssertEqual(app.textFields["Command"].value as? String, "Command", "sent, not put on the line")
        screenshot(app, named: "keyboard-history-send")
    }

    @MainActor
    func testTheLinesToSelect() throws {
        let app = try openSentGame()
        app.buttons["Game"].tap()
        app.buttons["Select text"].tap()
        XCTAssertTrue(app.navigationBars["Select lines"].waitForExistence(timeout: 10))
        let stop = app.buttons["Stop selecting"]
        // From the newest, where the list opens
        app.pressKey(.upArrow)
        goDown(app, until: { stop.waitForExistence(timeout: 2) }, "Return selects a line")
        screenshot(app, named: "keyboard-select-lines")
    }
}
