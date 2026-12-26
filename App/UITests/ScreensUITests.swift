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
        let kept = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "look"), object: field)
        XCTAssertEqual(
            XCTWaiter().wait(for: [kept], timeout: 5), .completed, "the field holds \(field.value ?? "nothing")")
        // Selected whole, so typing replaces it; no command begins with the letter, whose suggestion the value would hold
        app.pressKey("x")
        let replaced = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "x"), object: field)
        XCTAssertEqual(
            XCTWaiter().wait(for: [replaced], timeout: 5), .completed, "the field holds \(field.value ?? "nothing")")
    }

    // Desktop's caret key, Tab for this game: from the input line to the text, and a key that types back again
    @MainActor
    func testTheCaretKeyGoesToTheTextAndAKeyThatTypesBackToTheInputLine() throws {
        let app = launch(["-uiTestScreen", "gameCaretTab"])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey(.tab)
        let left = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == false"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [left], timeout: 5), .completed, "the caret has the keys")
        app.pressKey("l")
        let back = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true AND value == %@", "l"), object: field)
        XCTAssertEqual(
            XCTWaiter().wait(for: [back], timeout: 5), .completed, "the field holds \(field.value ?? "nothing")")
    }

    // Return on the caret's line: its menu, which Esc closes, the caret keeping the keys
    @MainActor
    func testEnterOnTheCaretsLineOpensItsMenuAndEscapeKeepsTheCaret() throws {
        let app = launch(["-uiTestScreen", "gameCaretTab"])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey(.tab)
        let left = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == false"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [left], timeout: 5), .completed, "the caret has the keys")
        app.pressKey(.return)
        let copy = app.buttons["Copy line"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5), "the line's menu")
        app.pressKey(.escape)
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5))
        // Still in the text: a key that types goes back to the input line
        app.pressKey("l")
        let back = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true AND value == %@", "l"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 5), .completed)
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
        app.pressKey("?", modifierFlags: .command)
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

    // A scroll to a row that has gone by the time the list has its new ones ends the app
    @MainActor
    func testTheErrorConsoleOutlivesRowsThatGoAsErrorsPourIn() throws {
        for screen in ["errorConsoleDropping", "errorConsoleCleared"] {
            let app = launch(["-uiTestScreen", screen])
            XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 30), screen)
            Thread.sleep(forTimeInterval: 20)
            XCTAssertEqual(app.state, .runningForeground, screen)
        }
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

    // With an error a second, the newest is followed until the player scrolls back to read, and again from the end
    @MainActor
    func testTheErrorConsoleStaysWhereThePlayerReads2() throws {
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
        screenshot(app, named: "error-console-reading2")
        for _ in 0..<6 { app.swipeUp(velocity: .fast) }
        Thread.sleep(forTimeInterval: 1)
        let end = try errorsShown(in: app).max() ?? 0
        XCTAssertGreaterThan(end, read.max() ?? 0)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertGreaterThan(try errorsShown(in: app).max() ?? 0, end, "and followed again")
    }

    // Five errors a second, and a scroll that is not a finger's on the list, as VoiceOver's and a keyboard's are not
    @MainActor
    func testTheErrorConsoleGoesToItsTopWhileErrorsPourIn2() throws {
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

    // A scroll to a row that has gone by the time the list has its new ones ends the app
    @MainActor
    func testTheErrorConsoleOutlivesRowsThatGoAsErrorsPourIn2() throws {
        for screen in ["errorConsoleDropping", "errorConsoleCleared"] {
            let app = launch(["-uiTestScreen", screen])
            XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 30), screen)
            Thread.sleep(forTimeInterval: 20)
            XCTAssertEqual(app.state, .runningForeground, screen)
        }
    }

    @MainActor
    func testReadingOnInTheErrorConsolePassesOverNone2() throws {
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

    // With an error a second, the newest is followed until the player scrolls back to read, and again from the end
    @MainActor
    func testTheErrorConsoleStaysWhereThePlayerReads3() throws {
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
        screenshot(app, named: "error-console-reading3")
        for _ in 0..<6 { app.swipeUp(velocity: .fast) }
        Thread.sleep(forTimeInterval: 1)
        let end = try errorsShown(in: app).max() ?? 0
        XCTAssertGreaterThan(end, read.max() ?? 0)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertGreaterThan(try errorsShown(in: app).max() ?? 0, end, "and followed again")
    }

    // Five errors a second, and a scroll that is not a finger's on the list, as VoiceOver's and a keyboard's are not
    @MainActor
    func testTheErrorConsoleGoesToItsTopWhileErrorsPourIn3() throws {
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

    // A scroll to a row that has gone by the time the list has its new ones ends the app
    @MainActor
    func testTheErrorConsoleOutlivesRowsThatGoAsErrorsPourIn3() throws {
        for screen in ["errorConsoleDropping", "errorConsoleCleared"] {
            let app = launch(["-uiTestScreen", screen])
            XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 30), screen)
            Thread.sleep(forTimeInterval: 20)
            XCTAssertEqual(app.state, .runningForeground, screen)
        }
    }

    @MainActor
    func testReadingOnInTheErrorConsolePassesOverNone3() throws {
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
    func testTrim() throws {
        let app = launch(["-uiTestScreen", "errorConsoleStorm"])
        XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 60))
        var last = 0
        for round in 0..<30 {
            Thread.sleep(forTimeInterval: 5)
            let now = try errorsShown(in: app).max() ?? 0
            print("LOOK trim", round, now)
            XCTAssertGreaterThan(now, last, "followed")
            last = now
            if now > 3200 { break }
        }
        XCTAssertGreaterThan(last, 2100, "past the trim")
        app.swipeDown()
        Thread.sleep(forTimeInterval: 1)
        let read = try errorsShown(in: app)
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(try errorsShown(in: app), read)
    }

    @MainActor
    func testBackInTheStorm() throws {
        for round in 0..<5 {
            let app = launch(["-uiTestScreen", "errorConsoleStorm"])
            XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 60))
            Thread.sleep(forTimeInterval: 3)
            app.swipeDown()
            Thread.sleep(forTimeInterval: 1)
            let read = try errorsShown(in: app)
            Thread.sleep(forTimeInterval: 3)
            XCTAssertEqual(try errorsShown(in: app), read, "round \(round)")
        }
    }

    @MainActor
    func testTopAgain() throws {
        for round in 0..<6 {
            let app = launch(["-uiTestScreen", "errorConsoleFlooded"])
            XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 60))
            Thread.sleep(forTimeInterval: 2 + 0.037 * Double(round))
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 10)).tap()
            Thread.sleep(forTimeInterval: 3)
            XCTAssertLessThan(try errorsShown(in: app).max() ?? .max, 100, "round \(round)")
        }
    }

    @MainActor
    func testStorm() throws {
        let app = launch(["-uiTestScreen", "errorConsoleStorm"])
        XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 60))
        for round in 0..<6 {
            print("LOOK", round, try errorsShown(in: app))
            Thread.sleep(forTimeInterval: 5)
            print("LOOK followed", try errorsShown(in: app))
            app.swipeDown()
            Thread.sleep(forTimeInterval: 1)
            print("LOOK back", try errorsShown(in: app))
            for _ in 0..<4 { app.swipeUp(velocity: .fast) }
        }
        XCTAssertTrue(app.navigationBars["Error Console"].exists)
        XCTFail("for the log")
    }

    @MainActor
    func testLivesDropping() throws {
        let app = launch(["-uiTestScreen", "errorConsoleDropping"])
        XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 60))
        for second in 0..<18 {
            Thread.sleep(forTimeInterval: 5)
            print("LOOK Dropping", second * 5, app.state == .runningForeground)
            XCTAssertEqual(app.state, .runningForeground)
        }
    }

    @MainActor
    func testLivesCleared() throws {
        let app = launch(["-uiTestScreen", "errorConsoleCleared"])
        XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 60))
        for second in 0..<18 {
            Thread.sleep(forTimeInterval: 5)
            print("LOOK Cleared", second * 5, app.state == .runningForeground)
            XCTAssertEqual(app.state, .runningForeground)
        }
    }

    @MainActor
    func testLivesFlood() throws {
        let app = launch(["-uiTestScreen", "errorConsoleFlood"])
        XCTAssertTrue(app.navigationBars["Error Console"].waitForExistence(timeout: 60))
        for second in 0..<18 {
            Thread.sleep(forTimeInterval: 5)
            print("LOOK Flood", second * 5, app.state == .runningForeground)
            XCTAssertEqual(app.state, .runningForeground)
        }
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
    func testThePackageRepository() throws {
        try checkScreen(uiTestScreen: "packagesExplore", ready: "Enable accessibility")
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
