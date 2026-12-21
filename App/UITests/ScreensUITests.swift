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
        try checkScreen(uiTestScreen: "report", ready: "Ready to send")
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
    }

    // Desktop's caret key, Tab for this game: from the input line to the text, and a key that types back again
    @MainActor
    func testTheCaretKeyGoesToTheTextAndAKeyThatTypesBackToTheInputLine() throws {
        // An iPhone moves no keyboard focus to a view without Full Keyboard Access, and the caret then gives the keys
        // straight back to the input line
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(["-uiTestScreen", "gameCaretTab"])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.typeKey(.tab, modifierFlags: [])
        let left = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == false"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [left], timeout: 5), .completed, "the caret has the keys")
        app.typeKey("l", modifierFlags: [])
        let back = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true AND value == %@", "l"), object: field)
        XCTAssertEqual(
            XCTWaiter().wait(for: [back], timeout: 5), .completed, "the field holds \(field.value ?? "nothing")")
    }

    // Return on the caret's line: its menu, which Esc closes, the caret keeping the keys
    @MainActor
    func testEnterOnTheCaretsLineOpensItsMenuAndEscapeKeepsTheCaret() throws {
        // As the caret's test: an iPhone gives the text no keyboard focus
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(["-uiTestScreen", "gameCaretTab"])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.typeKey(.tab, modifierFlags: [])
        let left = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == false"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [left], timeout: 5), .completed, "the caret has the keys")
        app.typeKey(.return, modifierFlags: [])
        let copy = app.buttons["Copy line"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5), "the line's menu")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5))
        // Still in the text: a key that types goes back to the input line
        app.typeKey("l", modifierFlags: [])
        let back = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true AND value == %@", "l"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 5), .completed)
    }

    @MainActor
    func testCommandEOpensTheScriptLibraryAndEscapeClosesIt() throws {
        let app = launch(["-uiTestScreen", "game"])
        let scripts = app.buttons["Scripts of Fake"]
        XCTAssertTrue(scripts.waitForExistence(timeout: 30))
        app.typeKey("e", modifierFlags: .command)
        let triggers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Triggers")).firstMatch
        XCTAssertTrue(triggers.waitForExistence(timeout: 10), "the library's kinds")
        // Help's key does nothing behind the library: About cannot show over it, nor come once it has gone
        app.typeKey("?", modifierFlags: .command)
        XCTAssertFalse(app.navigationBars["Help and about"].waitForExistence(timeout: 2))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(triggers.waitForNonExistence(timeout: 10), "Escape is the library's Done")
        XCTAssertTrue(scripts.waitForExistence(timeout: 10), "back on the game screen")
        XCTAssertFalse(app.navigationBars["Help and about"].waitForExistence(timeout: 2))
        scripts.tap()
        XCTAssertTrue(triggers.waitForExistence(timeout: 10), "the button opens the library again")
    }

    @MainActor
    func testProbeCommandEAfterTheInputLineIsTapped() throws {
        let app = launch(["-uiTestScreen", "game"])
        XCTAssertTrue(app.buttons["Scripts of Fake"].waitForExistence(timeout: 30))
        sleep(5)
        app.textFields["Command"].tap()
        sleep(2)
        app.typeKey("e", modifierFlags: .command)
        let triggers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Triggers")).firstMatch
        XCTAssertTrue(triggers.waitForExistence(timeout: 10), "probe: command-E after a tap")
    }

    @MainActor
    func testProbeCommandEOnceConnectedShows() throws {
        let app = launch(["-uiTestScreen", "game"])
        XCTAssertTrue(app.buttons["Scripts of Fake"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Connected"].waitForExistence(timeout: 30))
        app.typeKey("e", modifierFlags: .command)
        let triggers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Triggers")).firstMatch
        XCTAssertTrue(triggers.waitForExistence(timeout: 10), "probe: command-E once Connected shows")
    }

    @MainActor
    func testProbeCommandETwice() throws {
        let app = launch(["-uiTestScreen", "game"])
        XCTAssertTrue(app.buttons["Scripts of Fake"].waitForExistence(timeout: 30))
        app.typeKey("e", modifierFlags: .command)
        sleep(3)
        app.typeKey("e", modifierFlags: .command)
        let triggers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Triggers")).firstMatch
        XCTAssertTrue(triggers.waitForExistence(timeout: 10), "probe: command-E a second time")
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
        try checkScreen(uiTestScreen: "listedGame", ready: "Close")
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
    func testTheScriptLibrary() throws {
        // The rows' text the audit takes for cut, shown whole: `misreadRowTexts`
        try checkScreen(uiTestScreen: "scripts", ready: "Scripts", waiving: true)
    }

    @MainActor
    func testTheVariables() throws {
        try checkScreen(uiTestScreen: "variables", ready: "Variables")
    }

    @MainActor
    func testTheErrorConsole() throws {
        try checkScreen(uiTestScreen: "errorConsole", ready: "Error Console")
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
        try checkScreen(uiTestScreen: "switcher", ready: "Open games")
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
