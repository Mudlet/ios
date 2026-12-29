import XCTest

/// The game options sheet (emergency stop, timestamps) and the search over the game's text, against the fake engine
final class GameExtrasUITests: UITestCase {
    @MainActor
    private func openGame(_ arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments)
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func send(_ app: XCUIApplication, _ line: String) {
        let field = app.textFields["Command"].exists ? app.textFields["Command"] : app.secureTextFields["Password"]
        field.tap()
        field.typeText(line + "\n")
    }

    @MainActor
    func testTheEmergencyStopAndTimestampsFollowTheEngine() throws {
        let app = openGame()
        app.buttons["Game"].tap()
        app.buttons["Game options"].tap()
        let stop = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Emergency stop'")).firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        screenshot(app, named: "game-options")
        try audit(app)
        stop.switches.firstMatch.tap()
        // A Form's Toggle may merge its description into the switch's label, so it is not looked for on its own
        expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: stop)
        waitForExpectations(timeout: 5)
        let stopped = "Scripts are stopped. What you type goes to the game as it is."
        XCTAssertTrue(stop.label.contains(stopped) || app.staticTexts[stopped].exists)
        let stamps = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Timestamps'")).firstMatch
        stamps.switches.firstMatch.tap()
        XCTAssertEqual(stamps.value as? String, "1")
    }

    /// The title says what the emergency stop holds, for VoiceOver in its label, as Android's title does
    @MainActor
    func testTheTitleSaysTheScriptsAreStoppedWhileTheyAre() throws {
        let app = openGame()
        let stoppedTitle = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Abandoned Realms' AND label CONTAINS 'scripts stopped'")
        ).firstMatch
        XCTAssertFalse(stoppedTitle.exists)
        app.buttons["Game"].tap()
        app.buttons["Game options"].tap()
        let stop = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Emergency stop'")).firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        stop.switches.firstMatch.tap()
        expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: stop)
        waitForExpectations(timeout: 5)
        app.buttons["Done"].tap()
        XCTAssertTrue(stoppedTitle.waitForExistence(timeout: 5))
        app.buttons["Game"].tap()
        app.buttons["Game options"].tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        stop.switches.firstMatch.tap()
        expectation(for: NSPredicate(format: "value == '0'"), evaluatedWith: stop)
        waitForExpectations(timeout: 5)
        app.buttons["Done"].tap()
        XCTAssertTrue(stoppedTitle.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testARefusedRecordingSaysWhy() throws {
        let app = openGame()
        app.buttons["Game"].tap()
        app.buttons["Game options"].tap()
        let record = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Record a replay'")).firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        record.switches.firstMatch.tap()
        let alert = app.alerts["Mudlet could not do that"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(
            alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'setReplayRecording'")).firstMatch.exists)
        alert.buttons["OK"].tap()
        XCTAssertEqual(record.value as? String, "0")
    }

    @MainActor
    func testTheSearchFindsALineOfTheGamesText() throws {
        let app = openGame()
        app.buttons["Game"].tap()
        app.buttons["Search the text"].tap()
        let field = app.textFields["Search the game's text"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let welcome = app.staticTexts["Welcome to Fake MUD!"]
        XCTAssertFalse(marked(welcome))
        field.typeText("welcome\n")
        XCTAssertTrue(app.staticTexts["Found"].waitForExistence(timeout: 5))
        XCTAssertTrue(marked(welcome), "the match is marked in the text")
        let jump = app.buttons["Jump to newest"]
        XCTAssertTrue(jump.exists, "new text does not scroll the match away")
        app.buttons["Find older"].tap()
        XCTAssertTrue(app.staticTexts["No more above"].waitForExistence(timeout: 5))
        screenshot(app, named: "console-search")
        try audit(app)
        app.buttons["Close the search"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertFalse(marked(welcome), "the marks go with the search")
        XCTAssertTrue(jump.waitForNonExistence(timeout: 5), "the text's end, in view, is followed again")
    }

    /// Whether the line has a search's match in it, by a stretch of yellow longer than any stroke of its own yellow text
    @MainActor
    private func marked(_ line: XCUIElement) -> Bool {
        guard let image = line.screenshot().image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            XCTFail("no picture of the line")
            return false
        }
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        pixels.withUnsafeMutableBytes { bytes in
            CGContext(
                data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        var stretch = 0
        for pixel in 0..<image.width * image.height {
            let yellow = pixels[pixel * 4] > 240 && pixels[pixel * 4 + 1] > 240 && pixels[pixel * 4 + 2] < 40
            stretch = yellow && pixel % image.width > 0 ? stretch + 1 : 0
            if stretch == 60 { return true }
        }
        return false
    }

    @MainActor
    func testTheSearchStepsWithCommandGAndClosesWithEscape() throws {
        let app = openGame()
        app.buttons["Game"].tap()
        app.buttons["Search the text"].tap()
        let field = app.textFields["Search the game's text"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.typeText("welcome")
        app.pressKey("g", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["Found"].waitForExistence(timeout: 5))
        app.pressKey("g", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["No more above"].waitForExistence(timeout: 5))
        app.pressKey(.escape)
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "Escape closes the search")
        let line = app.textFields["Command"]
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: line)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the input line takes the keyboard")
        // Opened again, it is empty, with nothing for its arrows to find
        app.pressKey("f", modifierFlags: .command)
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Find older"].isEnabled)
        XCTAssertFalse(app.buttons["Find newer"].isEnabled)
    }

    @MainActor
    func testALinesMenuCopiesItAndOpensTheSearch() throws {
        let app = openGame()
        // A long press opens the menu a mouse's right click does, which XCUITest cannot make
        app.staticTexts["Welcome to Fake MUD!"].press(forDuration: 1)
        XCTAssertTrue(app.buttons["Copy line"].waitForExistence(timeout: 5))
        // ShareLink's own label, which a menu gives an ellipsis
        XCTAssertTrue(app.buttons["Share…"].exists)
        screenshot(app, named: "console-line-menu")
        app.buttons["Search the text"].tap()
        XCTAssertTrue(app.textFields["Search the game's text"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testALinesMenuMakesATriggerFromIt() throws {
        let app = openGame()
        app.staticTexts["Welcome to Fake MUD!"].press(forDuration: 1)
        let make = app.buttons["Make a trigger from this line"]
        XCTAssertTrue(make.waitForExistence(timeout: 5))
        make.tap()
        XCTAssertTrue(app.navigationBars["Make a Trigger"].waitForExistence(timeout: 10))
        // A button for each of the line's words
        XCTAssertTrue(app.buttons["Welcome"].exists)
        XCTAssertTrue(app.buttons["Fake"].exists)
        screenshot(app, named: "trigger-from-line")
        app.navigationBars.buttons["Scripts"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testTheOptionsAtTheLargestTextSizeAndRightToLeft() throws {
        for (name, arguments) in [("largest-text", Self.largestText), ("right-to-left", Self.rightToLeft)] {
            let app = openGame(arguments)
            app.buttons["Game"].tap()
            app.buttons["Game options"].tap()
            XCTAssertTrue(
                app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Emergency stop'")).firstMatch
                    .waitForExistence(timeout: 10))
            screenshot(app, named: "game-options-" + name)
            try audit(app)
        }
    }
}
