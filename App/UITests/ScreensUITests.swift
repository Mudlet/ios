import XCTest

// Each screen as UITestScreens opens it, over the fake engine with one game connected: as it is, at the largest text
// size, in double-length strings and right to left, each photographed and audited
final class ScreensUITests: UITestCase {
    @MainActor
    func testHelpAndAbout() throws {
        try checkScreen(uiTestScreen: "about", ready: "Version")
    }

    @MainActor
    func testReportAProblem() throws {
        // The buttons' text the audit takes for cut, shown whole: `misreadRowTexts`
        // At the largest size what introduces the report fills the screen, and the rest is made once scrolled to
        try checkScreen(uiTestScreen: "report", ready: "Ready to send", readyBelow: true, waiving: true)
    }

    @MainActor
    func testTheFontsOfTheGamesText() throws {
        try checkScreen(uiTestScreen: "fontList", ready: "Device default")
    }

    @MainActor
    func testTheGameScreen() throws {
        try checkScreen(uiTestScreen: "game", ready: "Welcome to Fake MUD!")
    }

    @MainActor
    func testTheGameScreenWithItsScriptsWindowsAndBar() throws {
        try checkScreen(uiTestScreen: "gameScriptWindows", ready: "say hello")
    }

    @MainActor
    func testThePackagesCommandsAreInTheExtensionsMenu() throws {
        let app = launch(["-uiTestScreen", "gameScriptWindows"])
        let chat = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Ann: hi all")).firstMatch
        XCTAssertTrue(chat.waitForExistence(timeout: 30), "the chat window's line")
        let extensions = app.buttons["Extensions"]
        XCTAssertTrue(extensions.waitForExistence(timeout: 10))
        extensions.tap()
        XCTAssertTrue(app.buttons["Show the chat"].waitForExistence(timeout: 5))
        screenshot(app, named: "extensions-menu")
    }

    // A pinch draws a script's console larger at once, and it stays so once the engine reports the size it was given,
    // after the size the pinch reached is no longer drawn by itself
    @MainActor
    func testAPinchSizesAScriptsConsoleAndTheSizeStays() throws {
        let app = launch(["-uiTestScreen", "gameScriptWindows"])
        let line = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Ann: hi all")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 30), "the chat window's line")
        let before = line.frame.height
        line.pinch(withScale: 2, velocity: 1)
        let grown = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in line.frame.height > before * 1.3 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [grown], timeout: 5), .completed, "drawn larger")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertGreaterThan(line.frame.height, before * 1.3, "still larger")
        screenshot(app, named: "script-console-pinched")
    }

    @MainActor
    func testTheTitleBarsScriptsButtonOpensTheScriptLibraryAndDoneClosesIt() throws {
        let app = launch(["-uiTestScreen", "game"])
        let scripts = app.buttons["Scripts of Fake"]
        XCTAssertTrue(scripts.waitForExistence(timeout: 30))
        scripts.tap()
        // The kind's row is read with its count
        let triggers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Triggers")).firstMatch
        XCTAssertTrue(triggers.waitForExistence(timeout: 10), "the library's kinds")
        screenshot(app, named: "scripts-from-the-game")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(scripts.waitForExistence(timeout: 10), "back on the game screen")
    }

    // Desktop's "Auto clear the input line after you sent text", off for this game: the line sent stays
    @MainActor
    func testASentLineStaysWhileTheGameKeepsIt() throws {
        let app = launch(["-uiTestScreen", "gameKeepsSentLine"])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        field.typeText("look\n")
        // Sent, not merely left on the line
        XCTAssertTrue(app.staticTexts["The Square"].waitForExistence(timeout: 10))
        waitForText("look", in: field)
        // Selected whole, so typing replaces it; no command begins with the letter, whose suggestion the value would hold
        app.pressKey("x")
        waitForText("x", in: field)
    }

    // Desktop's caret key, Tab for this game: from the input line to the text, and a key that types back again
    @MainActor
    func testTheCaretKeyGoesToTheTextAndAKeyThatTypesBackToTheInputLine() throws {
        let app = launch(["-uiTestScreen", "gameCaretTab"])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        app.pressKey("l")
        let back = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true AND value == %@", "l"), object: field)
        // One look takes over 4 s on a slow Mac
        XCTAssertEqual(
            XCTWaiter().wait(for: [back], timeout: 20), .completed, "the field holds \(field.value ?? "nothing")")
    }

    // One press, however long: iOS also repeats a short one while the app is too slow to see it end
    @MainActor
    func testTheCaretKeyHeldGoesToTheTextOrBackOnce() throws {
        let app = launch(["-uiTestScreen", "gameCaretTab"])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        // Of several lengths, as a key that repeats an even number of times ends in the text too
        for seconds in [0.7, 0.8, 0.9, 1.0, 1.1, 1.2] {
            app.holdKey(.tab, for: seconds)
            // Past the last repeat and what the focus takes
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertFalse(hasKeys(field), "held for \(seconds) s, the text has the keys")
            app.holdKey(.tab, for: seconds)
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(hasKeys(field), "held for \(seconds) s again, the input line has the keys")
            if !hasKeys(field) { field.tap() }
        }
    }

    @MainActor
    func testTheCaretTakesTheKeysOfAKeyboardAttachedFromTheStartAndGivesThemBack() {
        checkTheCaretsKeys(launch(["-uiTestScreen", "gameCaretTab"] + Self.lastingKeyboard))
    }

    // The map takes the focus too
    @MainActor
    func testTheCaretTakesTheKeysWithTheMapBesideTheText() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's map beside the text")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch(["-uiTestScreen", "gameCaretTabMap"] + Self.lastingKeyboard)
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 30))
        checkTheCaretsKeys(app)
    }

    /// To the text by the caret key, whose Return is the line's menu, and back by the caret key, Escape and a letter
    @MainActor
    private func checkTheCaretsKeys(_ app: XCUIApplication) {
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        waitForKeys(true, field, "the tapped line has the keys")
        for (key, name) in [(XCUIKeyboardKey.tab, "the caret key"), (.escape, "Escape")] {
            app.pressKey(.tab)
            waitForKeys(false, field, "the caret has the keys, then \(name)")
            app.pressKey(.return)
            let copy = app.buttons["Copy line"]
            XCTAssertTrue(copy.waitForExistence(timeout: 20), "the line's menu, then \(name)")
            // Held, it does no more than close the menu
            app.holdKey(.escape, for: 1)
            XCTAssertTrue(copy.waitForNonExistence(timeout: 20))
            // The caret has the keys back a moment after its menu has gone
            Thread.sleep(forTimeInterval: 1)
            waitForKeys(false, field, "the caret has the keys after its line's menu, then \(name)")
            app.pressKey(key)
            waitForKeys(true, field, "the line has the keys back by \(name)")
        }
        for number in 1...3 {
            app.pressKey(.tab)
            waitForKeys(false, field, "the caret has the keys, \(number)")
            app.pressKey(.tab)
            waitForKeys(true, field, "the line has the keys back, \(number)")
        }
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys, then a letter")
        app.pressKey("l")
        waitForKeys(true, field, "the line has the keys back by a letter")
        waitForText("l", in: field)
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys, then the settings")
        app.pressKey("p", modifierFlags: .command)
        let settings = app.navigationBars["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        // Its search or a row has the keys a moment after it is up
        Thread.sleep(forTimeInterval: 1)
        app.pressKey(.escape)
        XCTAssertTrue(settings.waitForNonExistence(timeout: 20))
        waitForKeys(true, field, "the line has the keys after the settings")
        app.pressKey("o")
        waitForText("lo", in: field)
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys, then the history")
        app.buttons["History"].tap()
        let history = app.navigationBars["Command history"]
        XCTAssertTrue(history.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1)
        // Not Escape, which ends the search it opens with
        app.buttons["Close the history"].firstMatch.tap()
        XCTAssertTrue(history.waitForNonExistence(timeout: 20))
        waitForKeys(true, field, "the line has the keys after the history")
        app.pressKey("k")
        waitForText("lok", in: field)
        app.pressKey(.return)
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys, then a command of the history")
        app.buttons["History"].tap()
        XCTAssertTrue(history.waitForExistence(timeout: 20))
        app.buttons["lok"].firstMatch.tap()
        XCTAssertTrue(history.waitForNonExistence(timeout: 20))
        waitForKeys(true, field, "the line has the keys for the command picked")
        waitForText("lok", in: field)
    }

    // The tour keeps the line from its keys for longer than they are asked for once Help has gone
    @MainActor
    func testTheLineHasTheCaretsKeysAfterTheTour() {
        let app = XCUIApplication()
        app.launchArguments +=
            ["-uiTestScreen", "startWithMapCaretTab"] + Self.lastingKeyboard + Self.fakeEngine
            + Self.noNotificationsExplanation + Self.noCallouts + Self.reset
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        profileRow(app, "Fake").tap()
        let (welcome, skip) = (app.staticTexts["Welcome to Mudlet!"], app.buttons["Skip tour"])
        XCTAssertTrue(welcome.waitForExistence(timeout: 30))
        skip.tap()
        let field = app.textFields["Command"]
        waitForKeys(true, field, "the line has the keys after the first tour")
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        app.buttons["Game"].tap()
        app.buttons["gameMenuAbout"].tap()
        let again = app.buttons["Take a UI tour"]
        scrollTo(again, in: app)
        again.tap()
        XCTAssertTrue(welcome.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 8)
        skip.tap()
        waitForKeys(true, field, "the line has the keys after the tour")
        app.pressKey("l")
        waitForText("l", in: field)
    }

    @MainActor
    func testTheLineHasTheCaretsKeysAfterTheOpenGames() {
        let app = launch(["-uiTestScreen", "startWithMapCaretTab"] + Self.lastingKeyboard)
        profileRow(app, "Fake").tap()
        let field = app.textFields["Command"]
        waitForKeys(true, field, "the line has the keys")
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        app.buttons["Game"].tap()
        app.buttons["Games…"].tap()
        let another = app.buttons["Open another game"].firstMatch
        XCTAssertTrue(another.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1)
        app.pressKey(.escape)
        XCTAssertTrue(another.waitForNonExistence(timeout: 20))
        waitForKeys(true, field, "the line has the keys after the open games")
        app.pressKey("l")
        waitForText("l", in: field)
    }

    @MainActor
    func testTheLineHasTheCaretsKeysAfterHelpAndAbout() {
        let app = launch(["-uiTestScreen", "gameCaretTab"] + Self.lastingKeyboard)
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        app.buttons["Game"].tap()
        app.buttons["gameMenuAbout"].tap()
        let help = app.navigationBars["Help and about"]
        XCTAssertTrue(help.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1)
        app.pressKey(.escape)
        XCTAssertTrue(help.waitForNonExistence(timeout: 20), "Escape closes Help and about")
        waitForKeys(true, field, "the line has the keys after Help and about")
        app.pressKey("l")
        waitForText("l", in: field)
    }

    // The menu it is picked in takes the caret's keys, which the line is not to have over the search's field
    @MainActor
    func testASearchFromTheCaretByTheMenuHasTheKeys() {
        let app = launch(["-uiTestScreen", "gameCaretTab"] + Self.lastingKeyboard)
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        app.buttons["Game"].tap()
        app.buttons["Search the text"].tap()
        let search = app.textFields["Search the game's text"]
        waitForKeys(true, search, "the search has the keys")
        // As long as the line asks for them
        Thread.sleep(forTimeInterval: 3)
        app.pressKey("w")
        waitForText("w", in: search)
    }

    // The menu hangs on the line, which is brought back into view for it
    @MainActor
    func testEnterOnTheCaretsLineScrolledFarAwayOpensItsMenu() {
        let app = launch(["-uiTestScreen", "gameCaretTabLong"] + Self.lastingKeyboard)
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        app.pressKeyKeepingFocus(.upArrow, modifierFlags: .command)
        let first = app.staticTexts["Line 0 of a long game"]
        waitUntilInView(first)
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        for _ in 0..<3 { console.swipeUp(velocity: .fast) }
        XCTAssertFalse(first.exists && first.isHittable, "still in view")
        app.pressKeyKeepingFocus(.return, modifierFlags: [])
        let copy = app.buttons["Copy line"]
        XCTAssertTrue(copy.waitForExistence(timeout: 20), "the line's menu")
        app.pressKeyKeepingFocus(.escape, modifierFlags: [])
        XCTAssertTrue(copy.waitForNonExistence(timeout: 20), "the menu closed")
        waitUntilInView(first)
    }

    // The first lines of a long game are not drawn while the newest show
    @MainActor
    func testTheCaretGoesToTheFirstLineOfALongGameAndBack() throws {
        let app = launch(["-uiTestScreen", "gameCaretTabLong"] + Self.lastingKeyboard)
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        let first = app.staticTexts["Line 0 of a long game"]
        XCTAssertFalse(first.exists)
        app.pressKeyKeepingFocus(.upArrow, modifierFlags: .command)
        // Drawn before the view gets there
        waitUntilInView(first)
        app.pressKeyKeepingFocus(.downArrow, modifierFlags: .command)
        let last = app.staticTexts["Line 1999 of a long game"]
        waitUntilInView(last)
        XCTAssertTrue(first.waitForNonExistence(timeout: 10))
    }

    // One line up scrolls nothing: with the caret gone the text's end, still in view, is followed again
    @MainActor
    func testTheEndIsFollowedAgainOnceTheCaretLeavesALineAboveIt() throws {
        let app = launch(["-uiTestScreen", "gameCaretTabLong"] + Self.lastingKeyboard)
        XCTAssertTrue(app.textFields["Command"].waitForExistence(timeout: 30))
        goALineUpAndBack(app)
    }

    // The match is no longer what is read once the player has gone on to the newest text
    @MainActor
    func testTheEndIsFollowedAgainAfterTheCaretWithASearchLeftOpen() throws {
        let app = launch(["-uiTestScreen", "gameCaretTabLong"] + Self.lastingKeyboard)
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey("f", modifierFlags: .command)
        let search = app.textFields["Search the game's text"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.typeText("Line 100 of\n")
        XCTAssertTrue(app.staticTexts["Found"].waitForExistence(timeout: 5))
        let jump = app.buttons["Jump to newest"]
        XCTAssertTrue(jump.waitForExistence(timeout: 5))
        jump.tap()
        XCTAssertTrue(jump.waitForNonExistence(timeout: 5))
        goALineUpAndBack(app)
        XCTAssertTrue(search.exists)
    }

    @MainActor
    private func goALineUpAndBack(_ app: XCUIApplication) {
        let field = app.textFields["Command"]
        field.tap()
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        app.pressKeyKeepingFocus(.upArrow, modifierFlags: [])
        let jump = app.buttons["Jump to newest"]
        XCTAssertTrue(jump.waitForExistence(timeout: 5))
        app.pressKeyKeepingFocus(.escape, modifierFlags: [])
        XCTAssertTrue(jump.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func waitUntilInView(_ line: XCUIElement) {
        let inView = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND isHittable == true"), object: line)
        XCTAssertEqual(XCTWaiter().wait(for: [inView], timeout: 10), .completed, "\(line) is not in view")
    }

    // Older lines are drawn above as the finger moves, which must not move the text
    @MainActor
    func testAFlickBackInALongGameGoesAsFarAsItGoes() throws {
        let app = launch(["-uiTestScreen", "gameCaretTabLong"])
        let last = app.staticTexts["Line 1999 of a long game"]
        XCTAssertTrue(last.waitForExistence(timeout: 30))
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        let middle = console.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.press(
            forDuration: 0.05, thenDragTo: console.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)),
            withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(app.buttons["Jump to newest"].waitForExistence(timeout: 5))
        let shown = app.staticTexts.matching(identifier: "consoleLine").allElementsBoundByIndex
            .filter { console.frame.intersects($0.frame) }
            .compactMap { $0.label.split(separator: " ").dropFirst().first.flatMap { Int($0) } }
        XCTAssertGreaterThan(try XCTUnwrap(shown.min()), 1900)
        XCTAssertLessThan(try XCTUnwrap(shown.max()), 1999)
    }

    // The line is far above the view by then, and only those near it are drawn
    @MainActor
    func testALinesMenuStaysOpenInAFight() throws {
        let app = launch(["-uiTestScreen", "gameFightOnceTouched"])
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        XCTAssertTrue(console.waitForExistence(timeout: 30))
        let before = try newestBlow(app)
        console.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.6)).press(forDuration: 1)
        let copy = app.buttons["Copy line"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5), "the line's menu")
        // XCUITest tells no frame of the menu's once the fight is on, though it stays where it is and takes taps
        let frame = copy.frame
        XCTAssertTrue(app.frame.contains(frame), "the item is at \(frame)")
        XCTAssertFalse(copy.waitForNonExistence(timeout: 20), "the menu closed by itself")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5), "the item took no tap")
        try waitForBlow(before + 100, app)
    }

    /// Waits until the fight's newest line on screen is past `number`. XCUITest asking for the screen again and again
    /// leaves the app few lines a second on some of CI's Macs, 39 in 24 s in run 52605631115
    @MainActor
    private func waitForBlow(_ number: Int, _ app: XCUIApplication, line: UInt = #line) throws {
        let deadline = Date.now + 120
        var newest = try newestBlow(app)
        while newest <= number, Date.now < deadline {
            Thread.sleep(forTimeInterval: 2)
            newest = try newestBlow(app)
        }
        XCTAssertGreaterThan(newest, number, line: line)
    }

    /// The number of the fight's newest line on screen
    @MainActor
    private func newestBlow(_ app: XCUIApplication) throws -> Int {
        var labels: [String] = []
        var left: [any XCUIElementSnapshot] = [try app.snapshot()]
        while let next = left.popLast() {
            labels.append(next.label)
            left += next.children
        }
        let numbers = labels.filter { $0.hasPrefix("Blow ") }.compactMap { Int($0.split(separator: " ")[1]) }
        return try XCTUnwrap(numbers.max(), "no line of the fight shows")
    }

    @MainActor
    func testTheCaretsMenuStaysOpenInAFight() throws {
        let app = launch(["-uiTestScreen", "gameCaretTabFight"] + Self.lastingKeyboard)
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        let before = try newestBlow(app)
        // From the newest line, which the caret would follow
        app.pressKey(.upArrow)
        app.pressKey(.return)
        let copy = app.buttons["Copy line"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5), "the line's menu")
        XCTAssertFalse(copy.waitForNonExistence(timeout: 8), "the menu closed by itself")
        app.pressKey(.escape)
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5))
        app.pressKeyKeepingFocus(.downArrow, modifierFlags: .command)
        try waitForBlow(before + 100, app)
    }

    // Return on the caret's line: its menu, which Esc closes, the caret keeping the keys
    @MainActor
    func testEnterOnTheCaretsLineOpensItsMenuAndEscapeKeepsTheCaret() throws {
        let app = launch(["-uiTestScreen", "gameCaretTab"])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        app.pressKey(.return)
        let copy = app.buttons["Copy line"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5), "the line's menu")
        app.pressKey(.escape)
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5))
        // Still in the text: a key that types goes back to the input line
        app.pressKey("l")
        let back = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true AND value == %@", "l"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 20), .completed)
    }

    // A focused field sees a key before the key commands do
    @MainActor
    func testTheCaretKeyCompletesNoWordOnItsWayToTheText() throws {
        let app = launch(["-uiTestScreen", "gameCaretTabAndUpBound"])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        field.typeText("zz")
        waitForText("zz", in: field)
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        XCTAssertEqual(field.value as? String, "zz")
        // Held, it may still be down as the line gets the keys back
        app.holdKey(.tab, for: 1)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(hasKeys(field), "the line has the keys back")
        XCTAssertEqual(field.value as? String, "zz")
    }

    @MainActor
    func testABindingOnUpRunsInPlaceOfTheHistory() throws {
        let app = launch(["-uiTestScreen", "gameCaretTabAndUpBound"])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey(.upArrow)
        XCTAssertTrue(app.staticTexts["bow"].waitForExistence(timeout: 10), "the binding's command")
        XCTAssertNotEqual(field.value as? String, "wave", "the history's last line")
    }

    @MainActor
    func testABindingOnALetterRunsFromTheCaret() throws {
        let app = launch(["-uiTestScreen", "gameCaretTabAndUpBound"])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        app.pressKey("b")
        XCTAssertTrue(app.staticTexts["bow"].waitForExistence(timeout: 10), "the binding's command")
        waitForKeys(true, field, "the line has the keys back")
        XCTAssertNotEqual(field.value as? String, "b")
        // Bound elsewhere on the keyboard alone, so typed
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys again")
        app.pressKeypad8()
        waitForText("8", in: field)
    }

    @MainActor
    func testABindingOnHelpsKeyRunsInPlaceOfHelp() throws {
        let app = launch(["-uiTestScreen", "startBindsHelpsKey"])
        profileRow(app, "Fake").tap()
        XCTAssertTrue(app.buttons["Scripts of Fake"].waitForExistence(timeout: 30))
        app.pressHelpKey()
        XCTAssertTrue(app.staticTexts["bow"].waitForExistence(timeout: 10), "the binding's command")
        let about = app.navigationBars["Help and about"]
        XCTAssertFalse(about.exists)
        // The caret takes no binding on a key that types nothing, so the key is Help's again
        let field = app.textFields["Command"]
        field.tap()
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        app.pressHelpKey()
        XCTAssertTrue(about.waitForExistence(timeout: 5))
    }

    @MainActor
    func testCommandEOpensTheScriptLibraryAndEscapeClosesIt() throws {
        let app = launch(["-uiTestScreen", "game"])
        let scripts = app.buttons["Scripts of Fake"]
        XCTAssertTrue(scripts.waitForExistence(timeout: 30))
        app.pressKey("e", modifierFlags: .command)
        let triggers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Triggers")).firstMatch
        XCTAssertTrue(triggers.waitForExistence(timeout: 10), "the library's kinds")
        // Help's key does nothing behind the library: About cannot show over it, nor come once it has gone
        app.pressHelpKey()
        XCTAssertFalse(app.navigationBars["Help and about"].waitForExistence(timeout: 2))
        app.pressKey(.escape)
        XCTAssertTrue(triggers.waitForNonExistence(timeout: 10), "Escape is the library's Done")
        XCTAssertTrue(scripts.waitForExistence(timeout: 10), "back on the game screen")
        XCTAssertFalse(app.navigationBars["Help and about"].waitForExistence(timeout: 2))
        scripts.tap()
        XCTAssertTrue(triggers.waitForExistence(timeout: 10), "the button opens the library again")
    }

    @MainActor
    func testTheConsolesOverline() throws {
        try checkScreen(uiTestScreen: "consoleStyles", ready: "Overlined")
    }

    @MainActor
    func testTheProfileEditor() throws {
        try checkScreen(uiTestScreen: "profileEditor", ready: "Address")
    }

    @MainActor
    func testANewProfile() throws {
        try checkScreen(uiTestScreen: "newProfile", ready: "Address")
    }

    @MainActor
    func testAListedGamesDetails() throws {
        // Its title, which the audit takes for cut, shown whole: `misreadBarTitles`
        try checkScreen(uiTestScreen: "listedGame", ready: "Close", waiving: true)
    }

    @MainActor
    func testTheChangelog() throws {
        try checkScreen(uiTestScreen: "changelog", ready: "No release notes yet")
    }

    @MainActor
    func testTheMap() throws {
        try checkScreen(uiTestScreen: "map", ready: "Find a room")
    }

    @MainActor
    func testTheSheetOfARoomsDetails() throws {
        try checkScreen(uiTestScreen: "mapRoomDetails", ready: "Symbol", waiving: true)
    }

    @MainActor
    func testTheSheetOfARoomsExits() throws {
        try checkScreen(uiTestScreen: "mapRoomExits", ready: "Exits of", waiving: true)
    }

    @MainActor
    func testTheMapDownloadedByItself() throws {
        try checkScreen(uiTestScreen: "mapAutoDownload", ready: "No map yet")
    }

    @MainActor
    func testTheSettingsPagesAndTheTopOfOne() throws {
        let app = launch(["-uiTestScreen", "settingsHub"])
        let page = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Colours'")).firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 30))
        screenshot(app, named: "settings-pages")
        try audit(app, waiving: true)
        // The audit leaves the list where it likes
        scrollEitherWay(to: page, in: app)
        page.tap()
        XCTAssertTrue(app.navigationBars["Colours"].waitForExistence(timeout: 10))
        let whose = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Only for Fake'")).firstMatch
        XCTAssertTrue(whose.waitForExistence(timeout: 10))
        screenshot(app, named: "settings-page-top")
        try audit(app, waiving: true)
    }

    @MainActor
    func testTheScriptLibrary() throws {
        // The rows' text the audit takes for cut, shown whole: `misreadRowTexts`
        try checkScreen(uiTestScreen: "scripts", ready: "Scripts", waiving: true)
    }

    /// The audit's findings on the library's rows are passed over by their crops: never of a row that is faint, nor of
    /// anything else
    @MainActor
    func testAFaintRowOfTheScriptLibraryIsStillAFinding() {
        func row(_ grey: CGFloat) -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: 282, height: 44)).image { context in
                UIColor(white: 0.98, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 0, width: 282, height: 44))
                ("Variables" as NSString).draw(
                    at: CGPoint(x: 8, y: 11),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 17), .foregroundColor: UIColor(white: grey, alpha: 1),
                    ])
            }
        }
        for label in ["Variables", "Variables Variables", "0", "12"] {
            XCTAssertTrue(Self.isAMisreadLibraryRow(label, crop: row(0)), label)
            // 3.2:1, then 1.5:1
            XCTAssertFalse(Self.isAMisreadLibraryRow(label, crop: row(0.55)), label)
            XCTAssertFalse(Self.isAMisreadLibraryRow(label, crop: row(0.8)), label)
        }
        for label in ["", "Variables of a script", "Pick an item to edit it."] {
            XCTAssertFalse(Self.isAMisreadLibraryRow(label, crop: row(0)), label)
        }
    }

    @MainActor
    func testTheVariablesSayWhatIsHiddenAndThatASearchFoundNone() throws {
        let app = launch(["-uiTestScreen", "variables"])
        let target = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'target'"))
            .firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 30))
        let hidden = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH 'timerID' AND label CONTAINS 'hidden'")
        ).firstMatch
        XCTAssertFalse(hidden.exists)
        app.switches["Show hidden variables"].switches.firstMatch.tap()
        XCTAssertTrue(hidden.waitForExistence(timeout: 5), "said, not shown by a colour alone")
        // The row fades in
        Thread.sleep(forTimeInterval: 1)
        try audit(app, waiving: true)

        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("zzz")
        let none = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'zzz'")).firstMatch
        XCTAssertTrue(none.waitForExistence(timeout: 5), "that nothing was found")
        screenshot(app, named: "variables-search-none")
    }

    @MainActor
    func testTheVariables() throws {
        try checkScreen(uiTestScreen: "variables", ready: "Variables", waiving: true)
    }

    @MainActor
    func testTheErrorConsole() throws {
        try checkScreen(uiTestScreen: "errorConsole", ready: "Error Console")
    }

    /// The numbers of the errors on the screen, in one go, as a row can be gone by the time it is asked about
    @MainActor
    private func errorsShown(in app: XCUIApplication) throws -> [Int] {
        let list = try app.collectionViews.firstMatch.snapshot()
        var numbers: Set<Int> = []
        func read(_ element: any XCUIElementSnapshot) {
            if list.frame.contains(element.frame), element.label.contains("error "),
                let number = element.label.components(separatedBy: "error ").last.flatMap({ Int($0) })
            {
                numbers.insert(number)
            }
            element.children.forEach(read)
        }
        list.children.forEach(read)
        return numbers.sorted()
    }

    // With an error a second, the newest is followed until the player scrolls back to read, and again from the end
    @MainActor
    func testTheErrorConsoleStaysWhereThePlayerReads() throws {
        let app = launch(["-uiTestScreen", "errorConsoleFilling"])
        XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 30))
        let first = try errorsShown(in: app).max() ?? 0
        Thread.sleep(forTimeInterval: 3)
        XCTAssertGreaterThan(
            try errorsShown(in: app).max() ?? 0, first, "the newest is followed: does ListFollower find the list?")
        app.swipeDown()
        app.swipeDown()
        Thread.sleep(forTimeInterval: 1)
        let read = try errorsShown(in: app)
        XCTAssertFalse(read.isEmpty)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(try errorsShown(in: app), read, "the list stays")
        screenshot(app, named: "error-console-reading")
        for _ in 0..<6 { app.swipeUp(velocity: .fast) }
        Thread.sleep(forTimeInterval: 1)
        let end = try errorsShown(in: app).max() ?? 0
        XCTAssertGreaterThan(end, read.max() ?? 0)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertGreaterThan(try errorsShown(in: app).max() ?? 0, end, "and followed again")
    }

    // Five errors a second, and a scroll that is not a finger's on the list, as VoiceOver's and a keyboard's are not
    @MainActor
    func testTheErrorConsoleGoesToItsTopWhileErrorsPourIn() throws {
        let app = launch(["-uiTestScreen", "errorConsoleFlooded"])
        XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 30))
        let first = try errorsShown(in: app).max() ?? 0
        Thread.sleep(forTimeInterval: 3)
        XCTAssertGreaterThan(try errorsShown(in: app).max() ?? 0, first + 10, "the newest is followed")
        // The status bar
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 10)).tap()
        Thread.sleep(forTimeInterval: 3)
        let top = try errorsShown(in: app)
        XCTAssertLessThan(top.max() ?? .max, 100)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(try errorsShown(in: app), top, "the list stays")
    }

    @MainActor
    func testReadingOnInTheErrorConsolePassesOverNone() throws {
        let app = launch(["-uiTestScreen", "errorConsoleFlooded"])
        XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 30))
        app.swipeDown()
        Thread.sleep(forTimeInterval: 10)
        var read = Set(try errorsShown(in: app))
        let first = try XCTUnwrap(read.max())
        // Without a fling, less than the screen at a time
        for _ in 0..<8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).press(
                forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)),
                withVelocity: .default, thenHoldForDuration: 0.3)
            read.formUnion(try errorsShown(in: app))
        }
        let last = try XCTUnwrap(read.max())
        XCTAssertGreaterThan(last, first + 20)
        XCTAssertEqual((first...last).filter { !read.contains($0) }, [], "each error that came is next")
    }

    @MainActor
    func testMakingATriggerFromALine() throws {
        try checkScreen(uiTestScreen: "triggerFromLine", ready: "Make a Trigger")
    }

    @MainActor
    func testThePackageManager() throws {
        try checkScreen(uiTestScreen: "packages", ready: "Delete old profiles")
    }

    @MainActor
    func testAPackagesPage() throws {
        try checkScreen(uiTestScreen: "packageDetail", ready: "Commands")
    }

    @MainActor
    func testThePackageRepository() throws {
        try checkScreen(uiTestScreen: "packagesExplore", ready: "Enable accessibility")
    }

    @MainActor
    func testARepositoryPackagesPage() throws {
        try checkScreen(uiTestScreen: "repositoryPackage", ready: "Install")
    }

    @MainActor
    func testAPackageIsReadAboutBeforeItIsInstalled() throws {
        let app = launch(["-uiTestScreen", "packagesExplore"])
        let row = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Enable accessibility'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        screenshot(app, named: "packages-explore")
        row.tap()
        let page = app.navigationBars["Enable accessibility"]
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Reads the game aloud"].exists)
        screenshot(app, named: "package-before-install")
        app.buttons["Install enable-accessibility"].tap()
        XCTAssertTrue(app.staticTexts["Installed"].waitForExistence(timeout: 20))
        XCTAssertTrue(page.exists)
        page.buttons.firstMatch.tap()
        // The list's own button is still one by itself
        app.buttons["Update generic_mapper"].tap()
        XCTAssertFalse(app.navigationBars["Generic Mapper"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testThePackageUpdates() throws {
        try checkScreen(uiTestScreen: "packagesUpdates", ready: "Generic Mapper")
    }

    @MainActor
    func testTheCommandHistory() throws {
        try checkScreen(uiTestScreen: "history", ready: "Command history")
    }

    @MainActor
    func testTheGameSwitcher() throws {
        try checkScreen(uiTestScreen: "switcher", ready: "Open games", waiving: true)
    }

    @MainActor
    func testARefusedCertificate() throws {
        try checkScreen(uiTestScreen: "certificate", ready: "Certificate not trusted")
    }

    @MainActor
    func testACertificateOnlyIgnoreAllLetsThroughOffersTheGamesSettings() throws {
        try checkScreen(uiTestScreen: "certificateOthers", ready: "Certificate not trusted")
    }

    // The password's field takes the input line's place under them, with the focus the line had
    @MainActor
    func testTheKeyboardStaysDownWhileTheSettingsAreOverAGameThatAsksForAPassword() throws {
        let app = launch(["-uiTestScreen", "gamePasswordUnderSettings"])
        let line = app.textFields["Command"]
        XCTAssertTrue(line.waitForExistence(timeout: 30))
        line.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.buttons["Game"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 12), "the keyboard is over the settings")
        screenshot(app, named: "settings-over-a-password")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the line has the keyboard again")
    }

    @MainActor
    func testGameSettingsOpenTheGamesSecurityPageAtIgnoreAll() throws {
        let app = launch(["-uiTestScreen", "gameRefusedCertificate"])
        let open = app.buttons["Game settings"]
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["Accept and connect"].exists)
        open.tap()
        XCTAssertTrue(app.navigationBars["Security"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.switches["Ignore all certificate errors"].waitForExistence(timeout: 5))
        screenshot(app, named: "certificate-game-settings")
        // At compact width the page is pushed over the list: Back to it
        if !app.navigationBars["Settings"].exists {
            app.navigationBars["Security"].buttons.firstMatch.tap()
        }
        XCTAssertTrue(app.staticTexts["Fake"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["New games"].exists, "opened from a game: its settings and the app's")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForNonExistence(timeout: 5))
    }

    // As on Android: over the switches, the one of them that would let it through marked
    @MainActor
    func testTheSecuritySettingsSayARefusedCertificate() throws {
        try checkScreen(uiTestScreen: "settingsSecurity", ready: "Certificate refused")
        let app = launch(["-uiTestScreen", "settingsSecurity"])
        XCTAssertTrue(app.staticTexts["The certificate is self-signed, and untrusted"].waitForExistence(timeout: 30))
        let marked = app.switches.matching(
            NSPredicate(
                format: "label CONTAINS 'Lets the refused certificate through' AND label CONTAINS 'self-signed'")
        ).firstMatch
        scrollTo(marked, in: app)
        XCTAssertTrue(marked.exists)
        XCTAssertEqual(
            app.switches.matching(NSPredicate(format: "label CONTAINS 'Lets the refused'")).count, 1, "and no other")
    }

    @MainActor
    func testTheLoggingSettingsListTheGamesLogs() throws {
        let app = launch(["-uiTestScreen", "settingsLogging"])
        let log = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '2026-12-26#10-00-00.html'")).firstMatch
        XCTAssertTrue(app.navigationBars["Logging"].waitForExistence(timeout: 30))
        scrollTo(log, in: app)
        XCTAssertTrue(log.exists)
        screenshot(app, named: "settings-logging")
        try audit(app)
        // The list's last text, which was not audited
        var heights: [CGFloat] = []
        for size in [[], Self.largestText] {
            let app = launch(["-uiTestScreen", "settingsLogging"] + size)
            let footer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'The logs of this'")).firstMatch
            XCTAssertTrue(app.navigationBars["Logging"].waitForExistence(timeout: 30))
            for _ in 0..<30 where !footer.exists { app.swipeUp() }
            XCTAssertTrue(footer.exists)
            heights.append(footer.frame.height)
        }
        XCTAssertGreaterThan(heights[1], heights[0] * 1.5, "it grows")
    }

    @MainActor
    func testCancellingTheCertificateQuestionOpensNoSettings() throws {
        let app = launch(["-uiTestScreen", "gameRefusedCertificate"])
        let cancel = app.navigationBars["Certificate"].buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 30))
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Security"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testTheSelfTest() throws {
        try checkScreen(uiTestScreen: "selfTest", ready: "Self-test")
    }
}
