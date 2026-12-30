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
                    // Mostly none has the focus until the next arrow, which gives it to the link just left
                    // (`LinkRowsUITests`)
                    let focused = app.cells.matching(NSPredicate(format: "hasFocus == true")).firstMatch
                    if !focused.waitForExistence(timeout: 1) { app.pressKey(arrow) }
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
        // To the button beside it
        app.pressKey(.rightArrow)
        app.pressKey(.return)
        XCTAssertTrue(added.waitForNonExistence(timeout: 5), "Return on the button removes the font")
        screenshot(app, named: "keyboard-fonts-removed")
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

    @MainActor
    func testTabLeavesTheColourSquare() throws { try checkTheColourSquare() }

    // Where the hue and the colours are not in sight at once
    @MainActor
    func testTabLeavesTheColourSquareAtTheLargestTextSize() throws { try checkTheColourSquare(Self.largestText) }

    // The square keeps the arrows, which change the colour
    @MainActor
    private func checkTheColourSquare(_ arguments: [String] = []) throws {
        let app = try openScreen("colourDialog", arguments)
        XCTAssertTrue(app.buttons["OK"].waitForExistence(timeout: 30))
        let hue = app.descendants(matching: .any)["Hue"].firstMatch
        // The rows of colours, and then the square, which the next arrow changes. It is made as it is scrolled to
        let square = app.descendants(matching: .any)["Saturation and brightness"].firstMatch
        var first: String?
        for _ in 0..<8 {
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 0.5)
            guard square.exists, let value = square.value as? String else { continue }
            if let first, value != first { break }
            first = value
        }
        XCTAssertNotEqual(square.value as? String, first, "the arrows come to the square")
        app.pressKey(.tab)
        XCTAssertTrue(hue.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
        let kept = hue.value as? String
        app.pressKey(.rightArrow)
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", kept ?? ""), object: hue)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed, "Tab goes on to the hue")
        screenshot(app, named: "keyboard-colour-hue")
        let picked = square.value as? String
        app.pressKeyKeepingFocus(.tab, modifierFlags: .shift)
        Thread.sleep(forTimeInterval: 0.5)
        app.pressKey(.downArrow)
        let darker = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@", picked ?? ""), object: square)
        XCTAssertEqual(XCTWaiter.wait(for: [darker], timeout: 5), .completed, "with Shift back to the square")
        app.pressKeyKeepingFocus(.tab, modifierFlags: .shift)
        app.pressKey(.return)
        let black = app.buttons.matching(NSPredicate(format: "label == 'Black' AND selected == YES")).firstMatch
        XCTAssertTrue(black.waitForExistence(timeout: 5), "and from there to the colours")
    }

    @MainActor
    func testTheWordsOfATriggerFromALine() throws {
        let app = try openScreen("triggerFromLine")
        let first = app.buttons["You"]
        let second = app.buttons["see"]
        XCTAssertTrue(second.waitForExistence(timeout: 30))
        let kept = second.value as? String
        XCTAssertEqual(first.value as? String, kept)
        app.pressKey(.downArrow)
        app.pressKey(.rightArrow)
        app.pressKey(.return)
        let changed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@", kept ?? ""), object: second)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed, "Return changes the word")
        XCTAssertEqual(first.value as? String, kept, "and no other")
        screenshot(app, named: "keyboard-trigger-words")
    }

    @MainActor
    func testTheColoursOfARoom() throws {
        let app = try openScreen("mapDrawn")
        let search = app.textFields["Find a room"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.tap()
        search.typeText("a\n")
        let room = button(app, "Gatehouse")
        XCTAssertTrue(room.waitForExistence(timeout: 10))
        room.tap()
        app.descendants(matching: .any)["Edit the map"].firstMatch.tap()
        let details = app.buttons["Room details"]
        XCTAssertTrue(details.waitForExistence(timeout: 10))
        details.tap()
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 10))
        let picked = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Environment' AND selected == YES")
        ).firstMatch
        XCTAssertFalse(picked.exists, "the room's own is none of these")
        // The arrows stay in a field, as everywhere, and Tab goes on: the name, the symbol, the weight, the first colour
        app.pressKey(.downArrow)
        for _ in 0..<3 { app.pressKey(.tab) }
        app.pressKey(.rightArrow)
        app.pressKey(.return)
        _ = picked.waitForExistence(timeout: 5)
        screenshot(app, named: "keyboard-room-colours")
        XCTAssertTrue(picked.exists, "Return picks a colour")
        XCTAssertTrue(app.buttons["Save"].exists)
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
    func testTheMapInFrontHasTheArrowsAgainAfterGameOptions() throws {
        try checkTheMapsArrows(after: "Game options")
    }

    @MainActor
    func testTheMapInFrontHasTheArrowsAgainAfterThePackages() throws {
        try checkTheMapsArrows(after: "Packages of", bar: "Packages")
    }

    @MainActor
    func testTheMapInFrontHasTheArrowsAgainAfterTheScripts() throws {
        try checkTheMapsArrows(after: "Scripts of", bar: "Scripts")
    }

    @MainActor
    func testTheMapInFrontHasTheArrowsAgainAfterTheSettings() throws {
        try checkTheMapsArrows(after: "Settings")
    }

    @MainActor
    func testTheMapInFrontHasTheArrowsAgainAfterHelp() throws {
        try checkTheMapsArrows(after: "Help and about")
    }

    @MainActor
    func testTheRoomSearchKeepsTheKeysAfterTheSettings() throws {
        let app = try openScreen("mapCorner")
        let map = app.navigationBars.buttons["Map"]
        XCTAssertTrue(map.waitForExistence(timeout: 30))
        map.tap()
        let search = app.textFields["Find a room"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("ga")
        app.buttons["Game"].tap()
        tapOnceStill(app.buttons["gameMenuSettings"])
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        app.pressKey(.escape)
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        // Longer than the map takes to ask for them
        Thread.sleep(forTimeInterval: 2)
        app.pressKey("t")
        XCTAssertEqual(search.value as? String, "gat", "still typed in")
    }

    /// Opens what the game menu's item names over the map in front, goes down in it, and closes it with Escape. `bar` is
    /// its title where it covers the whole screen, under which XCTest does not tell whether the menu can be tapped
    @MainActor
    private func checkTheMapsArrows(after item: String, bar: String? = nil) throws {
        let app = try openScreen("mapCorner")
        let map = app.navigationBars.buttons["Map"]
        XCTAssertTrue(map.waitForExistence(timeout: 30))
        map.tap()
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 10))
        let choice = button(app, item)
        // The scripts' is in the bar itself, where there is room
        if !choice.exists { app.buttons["Game"].tap() }
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
        let menu = app.navigationBars.buttons["Game"]
        func isUp(_ up: Bool) -> Bool {
            guard let bar else { return menu.wait(for: \.isHittable, toEqual: !up, timeout: 10) }
            let title = app.navigationBars[bar]
            return up ? title.waitForExistence(timeout: 10) : title.waitForNonExistence(timeout: 10)
        }
        XCTAssertTrue(isUp(true))
        Thread.sleep(forTimeInterval: 1)
        app.pressKey(.downArrow)
        app.pressKey(.downArrow)
        screenshot(app, named: "keyboard-map-under-\(item)")
        app.pressKey(.escape)
        // Out of its search first, where the arrows came to that
        if let bar, !app.navigationBars[bar].waitForNonExistence(timeout: 3) { app.pressKey(.escape) }
        XCTAssertTrue(isUp(false), "Escape closes it")
        let follow = app.buttons["Centre the map on you"].firstMatch
        XCTAssertFalse(follow.exists)
        // Pressed until it arrives, as the map has the keys back a moment after the sheet has gone
        for _ in 0..<6 where !follow.exists {
            app.pressKey(.rightArrow)
            Thread.sleep(forTimeInterval: 0.5)
        }
        screenshot(app, named: "keyboard-map-after-\(item)")
        XCTAssertTrue(follow.exists, "the map has the arrows again")
    }

    // Typed in, the input line kept the arrows under them
    @MainActor
    func testTheScriptsAndHelpOverTheInputLine() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(Self.lastingKeyboard)
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        let line = app.textFields["Command"]
        var typed = "s"
        line.tap()
        app.pressKey("s")
        waitForText(typed, in: line)
        for (open, row, title) in [
            ({ app.pressKey("e", modifierFlags: .command) }, "Triggers", "Triggers"),
            ({ app.pressHelpKey() }, "Report a problem", "Report a problem"),
            // The menu is over the game too as its item is taken
            (
                {
                    app.buttons["Game"].tap()
                    app.buttons["Help and about"].tap()
                }, "Report a problem", "Report a problem"
            ),
        ] {
            open()
            XCTAssertTrue(button(app, row).waitForExistence(timeout: 10), row)
            let page = app.navigationBars[title]
            let cell = app.cells.containing(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            for _ in 0..<12 where !cell.hasFocus { app.pressKey(.downArrow) }
            app.pressKey(.return)
            _ = page.waitForExistence(timeout: 5)
            screenshot(app, named: "keyboard-over-the-line-" + row)
            XCTAssertTrue(page.exists, "the arrows reach \(row)")
            for _ in 0..<4 where !line.isHittable {
                app.pressKey(.escape)
                _ = line.wait(for: \.isHittable, toEqual: true, timeout: 3)
                if app.buttons["Done"].firstMatch.exists, !line.isHittable { app.buttons["Done"].firstMatch.tap() }
            }
            let has = expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: line)
            wait(for: [has], timeout: 5)
            app.pressKey("x")
            typed += "x"
            waitForText(typed, in: line)
        }
    }

    // The map beside the text took the keys the line gave up
    @MainActor
    func testEscapeClosesWhatIsOverAGameWithTheMapBesideIt() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's map beside the text")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch(Self.lastingKeyboard)
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 10))
        let line = app.textFields["Command"]
        line.tap()
        let games = { app.pressKey("c", modifierFlags: [.command, .option]) }
        let (gamesUp, helpUp) = (app.buttons["Open another game"].firstMatch, app.navigationBars["Help and about"])
        for (open, up, row) in [
            (games, gamesUp, nil), ({ app.pressHelpKey() }, helpUp, nil), (games, gamesUp, "Open another game"),
            ({ app.pressHelpKey() }, helpUp, "Report a problem"),
        ] {
            open()
            XCTAssertTrue(up.waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 1)
            if let row {
                let cell = app.cells.containing(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
                for _ in 0..<12 where !cell.hasFocus { app.pressKey(.downArrow) }
                XCTAssertTrue(cell.hasFocus, "the arrows reach \(row)")
            }
            app.pressKey(.escape)
            XCTAssertTrue(up.waitForNonExistence(timeout: 5), "Escape closes \(up)")
            let has = expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: line)
            wait(for: [has], timeout: 5)
        }
    }

    @MainActor
    func testTheMapInFrontHasTheArrowsFromTheLineAndAgainAfterTheOpenGames() throws {
        let app = try openScreen("startWithMap")
        profileRow(app, "Fake").tap()
        let line = app.textFields["Command"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        let has = expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: line)
        wait(for: [has], timeout: 10)
        app.navigationBars.buttons["Map"].tap()
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 10))
        let follow = app.buttons["Centre the map on you"].firstMatch
        arrowsMoveTheMap(app, "from the line")
        follow.tap()
        XCTAssertTrue(follow.waitForNonExistence(timeout: 5))
        arrowsMoveTheMap(app, "once centred")
        follow.tap()
        XCTAssertTrue(follow.waitForNonExistence(timeout: 5))

        // Not by its key: the keyboard XCTest takes away for one, and that comes again, gives the map the focus by itself
        app.buttons["Game"].tap()
        app.buttons["Games…"].tap()
        let another = app.buttons["Open another game"].firstMatch
        XCTAssertTrue(another.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        app.pressKey(.escape)
        XCTAssertTrue(another.waitForNonExistence(timeout: 5), "Escape closes it")
        arrowsMoveTheMap(app, "after the open games")
    }

    // The caret has the keys with no field typed in
    @MainActor
    func testWhatComesOverTheCaretHasTheArrows() throws {
        let app = try openScreen("startWithMapCaretTab")
        profileRow(app, "Fake").tap()
        let line = app.textFields["Command"]
        XCTAssertTrue(line.waitForExistence(timeout: 30))
        waitForKeys(true, line, "the line has the keys")

        app.pressKey(.tab)
        waitForKeys(false, line, "the caret has the keys, then the open games")
        // Not by their key: the keyboard XCTest takes away for one, and that comes again, moves the focus by itself
        app.buttons["Game"].tap()
        app.buttons["Games…"].tap()
        let switcher = app.collectionViews["gameSwitcher"]
        XCTAssertTrue(switcher.waitForExistence(timeout: 20))
        let game = switcher.cells.containing(NSPredicate(format: "label CONTAINS 'Fake'")).firstMatch
        for _ in 0..<4 where !game.hasFocus { app.pressKey(.downArrow) }
        XCTAssertTrue(game.hasFocus, "the open games have the arrows")
        app.pressKey(.escape)
        XCTAssertTrue(switcher.waitForNonExistence(timeout: 20), "Escape closes the open games")
        waitForKeys(true, line, "the line has the keys after the open games")
        app.pressKey("l")
        waitForText("l", in: line)

        app.pressKey(.tab)
        waitForKeys(false, line, "the caret has the keys, then Help and about")
        app.buttons["Game"].tap()
        app.buttons["gameMenuAbout"].tap()
        let help = app.navigationBars["Help and about"]
        XCTAssertTrue(help.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1)
        let report = app.cells.containing(NSPredicate(format: "label BEGINSWITH 'Report a problem'")).firstMatch
        for _ in 0..<12 where !report.hasFocus { app.pressKey(.downArrow) }
        XCTAssertTrue(report.hasFocus, "Help and about has the arrows")
        app.pressKey(.escape)
        XCTAssertTrue(help.waitForNonExistence(timeout: 20), "Escape closes Help and about")
        waitForKeys(true, line, "the line has the keys after Help and about")

        app.pressKey(.tab)
        waitForKeys(false, line, "the caret has the keys, then the list")
        backToList(app)
        let row = app.cells.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        for _ in 0..<4 where !row.exists { app.pressKey(.downArrow) }
        XCTAssertTrue(row.exists, "the list has the arrows")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.4)).tap()
        waitForKeys(true, line, "the line has the keys after the list")
        app.pressKey("o")
        waitForText("lo", in: line)

        app.pressKey(.tab)
        waitForKeys(false, line, "the caret has the keys, then the map")
        app.navigationBars.buttons["Map"].tap()
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 20))
        arrowsMoveTheMap(app, "from the caret")
    }

    // Beside the text on its side, the map comes in front of it as the iPad is turned back
    @MainActor
    func testAMapATurnBringsOverTheCaretHasTheArrows() throws {
        let app = try openScreen("startWithMapCaretTab")
        profileRow(app, "Fake").tap()
        let line = app.textFields["Command"]
        XCTAssertTrue(line.waitForExistence(timeout: 30))
        waitForKeys(true, line, "the line has the keys")
        app.navigationBars.buttons["Map"].tap()
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 20))
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 3)
        line.tap()
        waitForKeys(true, line, "the line has the keys beside the map")
        app.pressKey(.tab)
        waitForKeys(false, line, "the caret has the keys")
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 4)
        arrowsMoveTheMap(app, "after the turn")
    }

    @MainActor
    func testABindingOnAnArrowRunsWithTheMapInFront() throws {
        let app = try openScreen("startWithMapAndKeysBound")
        profileRow(app, "Fake").tap()
        XCTAssertTrue(app.textFields["Command"].waitForExistence(timeout: 30))
        let map = app.navigationBars.buttons["Map"]
        map.tap()
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 20))
        arrowsMoveTheMap(app, "before the bound one", by: .leftArrow)
        let follow = app.buttons["Centre the map on you"].firstMatch
        follow.tap()
        XCTAssertTrue(follow.waitForNonExistence(timeout: 20))
        app.pressKey(.rightArrow)
        XCTAssertFalse(follow.waitForExistence(timeout: 2), "the map stays where it is")
        app.pressKey(.escape)
        XCTAssertFalse(
            app.textFields["Find a room"].waitForNonExistence(timeout: 2), "the map stays in front")
        map.tap()
        let bows = app.staticTexts.matching(NSPredicate(format: "label == 'bow'"))
        XCTAssertTrue(bows.element(boundBy: 1).waitForExistence(timeout: 20), "each binding's command")
    }

    @MainActor
    func testBindingsOnEscapeAndDownRunFromTheLineAndTheMapBesideTheText() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's map beside the text")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = try openScreen("startWithMapAndKeysBound")
        profileRow(app, "Fake").tap()
        let line = app.textFields["Command"]
        XCTAssertTrue(line.waitForExistence(timeout: 30))
        line.tap()
        waitForKeys(true, line, "the line has the keys")
        let bows = app.staticTexts.matching(NSPredicate(format: "label == 'bow'"))
        var ran = 0
        func runs(_ key: XCUIKeyboardKey, _ from: String, line: UInt = #line) {
            app.pressKey(key)
            ran += 1
            let told = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == %d", ran), object: bows)
            XCTAssertEqual(XCTWaiter().wait(for: [told], timeout: 20), .completed, "from \(from)", line: line)
        }
        app.pressKey("l")
        waitForText("l", in: line)
        runs(.escape, "the line")
        // Unselected, as the line's own Escape would leave it
        app.pressKey("o")
        waitForText("lo", in: line)

        let search = app.textFields["Find a room"]
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        search.tap()
        search.typeText("a\n")
        XCTAssertTrue(button(app, "Gatehouse").waitForExistence(timeout: 20))
        search.tap()
        waitForKeys(true, search, "the room search has the keys")
        runs(.downArrow, "the room search, with rooms found")
        XCTAssertTrue(hasKeys(search), "the rooms have not taken the keys")
        runs(.escape, "the room search")
        XCTAssertTrue(button(app, "Gatehouse").exists, "the rooms found stay")
        XCTAssertTrue(hasKeys(search), "nor has the line")
    }

    @MainActor
    func testATurnWithTheMapInFrontLeavesTheTextsSearchTheKeys() throws {
        let app = try openScreen("startWithMap")
        profileRow(app, "Fake").tap()
        XCTAssertTrue(app.textFields["Command"].waitForExistence(timeout: 10))
        app.navigationBars.buttons["Map"].tap()
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 10))
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 2)
        app.pressKey("f", modifierFlags: .command)
        let search = app.textFields["Search the game's text"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        app.pressKey("w")
        waitForText("w", in: search)
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 3)
        screenshot(app, named: "keyboard-search-after-a-turn")
        app.pressKey("x")
        waitForText("wx", in: search)
    }

    /// Pressed until one arrives, as the map has the keys a moment late
    @MainActor
    private func arrowsMoveTheMap(
        _ app: XCUIApplication, _ when: String, by arrow: XCUIKeyboardKey = .rightArrow, line: UInt = #line
    ) {
        let follow = app.buttons["Centre the map on you"].firstMatch
        XCTAssertFalse(follow.exists, when, line: line)
        for _ in 0..<6 where !follow.exists {
            app.pressKey(arrow)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(follow.exists, "the map has the arrows \(when)", line: line)
    }

    // It comes by itself, over the line being typed in
    @MainActor
    func testARefusedCertificateIsAnsweredWithTheKeyboardAlone() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let largestText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        for (accepts, text) in [(true, []), (true, largestText), (false, [])] {
            let app = launch(["-uiTestScreen", "gameRefusedCertificateAsTyped"] + text + Self.lastingKeyboard)
            let line = app.textFields["Command"]
            XCTAssertTrue(line.waitForExistence(timeout: 30))
            line.tap()
            app.pressKey("x")
            waitForText("x", in: line)
            app.pressKey(.return)
            let question = app.navigationBars["Certificate"]
            XCTAssertTrue(question.waitForExistence(timeout: 10))
            if accepts {
                // Not in its first moment. Accept is below the rows in view
                Thread.sleep(forTimeInterval: 2.5)
                for _ in 0..<40 where question.exists {
                    app.pressKey(.downArrow)
                    app.pressKey(.return)
                    _ = question.waitForNonExistence(timeout: 0.5)
                }
                XCTAssertFalse(question.exists, "the arrows and Return reach its Accept")
            } else {
                // Not in its first moment
                for _ in 0..<3 where question.exists {
                    app.pressKey(.escape)
                    _ = question.waitForNonExistence(timeout: 2)
                }
                XCTAssertFalse(question.exists, "Escape cancels it")
            }
            let has = expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: line)
            wait(for: [has], timeout: 5)
            app.terminate()
        }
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
