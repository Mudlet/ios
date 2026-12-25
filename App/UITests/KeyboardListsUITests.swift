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

    // Its headings are buttons too, and above them are links to other pages, so Return is undone where it did
    // something else
    @MainActor
    func testOnePagesRows() throws {
        let app = try openScreen("scriptsOnePage")
        let item = button(app, "You hit")
        XCTAssertTrue(item.waitForExistence(timeout: 30))
        let name = app.textFields["Name"]
        let page = app.navigationBars["Scripts"]
        var folded = false
        for _ in 0..<12 where !name.exists {
            app.pressKey(.downArrow)
            app.pressKey(.return)
            if name.waitForExistence(timeout: 2) { break }
            if !page.exists {
                app.navigationBars.buttons.element(boundBy: 0).tap()
                XCTAssertTrue(page.waitForExistence(timeout: 5))
            } else if !item.exists {
                folded = true
                app.pressKey(.return)
                XCTAssertTrue(item.waitForExistence(timeout: 5), "Return shows a heading's items again")
            }
        }
        XCTAssertTrue(folded, "Return hides a heading's items")
        XCTAssertTrue(name.exists, "Return unfolds an item")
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
        // The font added, the last in the list, is the one picked there
        let device = button(app, "Device default")
        XCTAssertTrue(device.waitForExistence(timeout: 30))
        XCTAssertFalse(device.isSelected)
        let added = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bitstream'")).element(boundBy: 1)
        XCTAssertTrue(added.wait(for: \.isSelected, toEqual: true, timeout: 10))
        goDown(app, until: { !added.isSelected }, "Return picks another font")
        screenshot(app, named: "keyboard-fonts")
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
}
