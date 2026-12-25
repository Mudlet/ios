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

    // Above the items are links to other pages, which the test comes back from, and headings, whose items it shows again
    @MainActor
    func testOnePagesRows() throws {
        let app = try openScreen("scriptsOnePage")
        let item = button(app, "You hit")
        XCTAssertTrue(item.waitForExistence(timeout: 30))
        let name = app.textFields["Name"]
        let page = app.navigationBars["Scripts"]
        func press(_ arrow: XCUIKeyboardKey, until done: () -> Bool, _ what: String) {
            for _ in 0..<8 {
                app.pressKey(arrow)
                app.pressKey(.return)
                if done() { return }
                if !page.exists {
                    app.navigationBars.buttons.element(boundBy: 0).tap()
                    XCTAssertTrue(page.waitForExistence(timeout: 5))
                } else if !item.exists, !name.exists {
                    app.pressKey(.return)
                    XCTAssertTrue(item.waitForExistence(timeout: 5), "Return shows a heading's items again")
                }
            }
            XCTFail(what)
        }
        press(.downArrow, until: { name.waitForExistence(timeout: 2) }, "Return unfolds an item")
        screenshot(app, named: "keyboard-one-page")
        // Its folder's heading, just above it
        press(
            .upArrow, until: { page.exists && item.waitForNonExistence(timeout: 2) && !name.exists },
            "Return hides a heading's items")
        screenshot(app, named: "keyboard-one-page-heading")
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
        // To the font added from above, and from below, rather than to the button beside it that removes it
        goDown(
            app, until: { added.wait(for: \.isSelected, toEqual: true, timeout: 2) }, "Return picks the font added")
        app.pressKey(.upArrow)
        app.pressKey(.return)
        XCTAssertTrue(added.wait(for: \.isSelected, toEqual: false, timeout: 5))
        for _ in 0..<2 { app.pressKey(.downArrow) }
        app.pressKey(.upArrow)
        screenshot(app, named: "keyboard-fonts-last")
        app.pressKey(.return)
        XCTAssertTrue(added.wait(for: \.isSelected, toEqual: true, timeout: 5), "and coming back up to it")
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
        // The same again, which changes nothing in the list
        app.pressKey("f", modifierFlags: .command)
        app.pressKey(.return)
        let card = app.buttons["Close the room"].firstMatch
        goDown(app, until: { card.waitForExistence(timeout: 2) }, "Return shows the room found")
        // The map has the keys then: an arrow moves it, away from the player
        let follow = app.buttons["Centre the map on you"].firstMatch
        XCTAssertFalse(follow.exists)
        app.pressKey(.rightArrow)
        XCTAssertTrue(follow.waitForExistence(timeout: 5), "the map has the arrows")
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
        XCTAssertEqual(app.textFields["Command"].value as? String, "look", "on the line, the last command sent")
        let answers = app.staticTexts.matching(NSPredicate(format: "label == 'The Square'"))
        XCTAssertEqual(answers.count, 1, "not sent")
        app.pressKey(.return)
        XCTAssertTrue(answers.element(boundBy: 1).waitForExistence(timeout: 5), "sent from the line")
        screenshot(app, named: "keyboard-history")
    }

    // As with the arrows, though the touch leaves the focus on no line
    @MainActor
    func testEscapeEndsATappedSelectionBeforeItClosesTheSheet() throws {
        let app = try openSentGame()
        app.buttons["Game"].tap()
        app.buttons["Select text"].tap()
        let sheet = app.navigationBars["Select lines"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        button(app, "The Square").tap()
        let stop = app.buttons["Stop selecting"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        app.pressKey(.escape)
        XCTAssertTrue(stop.waitForNonExistence(timeout: 5))
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "still there, with nothing selected")
        app.pressKey(.escape)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }

    // An 11-inch iPad held upright has no room for the map beside the text
    @MainActor
    func testTheMapInFrontHasTheArrowsAgainAfterSelectText() throws {
        let app = try openScreen("mapCorner")
        let map = app.navigationBars.buttons["Map"]
        XCTAssertTrue(map.waitForExistence(timeout: 30))
        map.tap()
        let search = app.textFields["Find a room"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        app.buttons["Game"].tap()
        app.buttons["Select text"].tap()
        let sheet = app.navigationBars["Select lines"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        let stop = app.buttons["Stop selecting"]
        goDown(app, until: { stop.waitForExistence(timeout: 2) }, "Return selects a line")
        app.pressKey(.escape)
        XCTAssertTrue(stop.waitForNonExistence(timeout: 5))
        app.pressKey(.escape)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        let follow = app.buttons["Centre the map on you"].firstMatch
        XCTAssertFalse(follow.exists)
        // Pressed until it arrives, as the map has the keys back a moment after the sheet has gone
        for _ in 0..<5 where !follow.exists {
            app.pressKey(.rightArrow)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(follow.exists, "the map has the arrows again")
    }

    @MainActor
    func testTheLinesToSelect() throws {
        let app = try openSentGame()
        app.textFields["Command"].typeText("say")
        app.buttons["Game"].tap()
        app.buttons["Select text"].tap()
        let sheet = app.navigationBars["Select lines"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        let stop = app.buttons["Stop selecting"]
        goDown(app, until: { stop.waitForExistence(timeout: 2) }, "Return selects a line")
        screenshot(app, named: "keyboard-select-lines")
        // The first ends the selection, the second the sheet
        app.pressKey(.escape)
        XCTAssertTrue(stop.waitForNonExistence(timeout: 5))
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "still there, with nothing selected")
        app.pressKey(.escape)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        // Typed until it arrives, as the line has the keyboard back a moment after the sheet has gone
        let line = app.textFields["Command"]
        for _ in 0..<10 where line.value as? String == "say" { app.pressKey("x") }
        XCTAssertTrue((line.value as? String)?.hasPrefix("sayx") == true, "the line has the keyboard back")
    }
}
