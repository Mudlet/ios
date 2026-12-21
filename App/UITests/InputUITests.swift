import XCTest

/// The input line's history, the command history sheet, pinned commands, Tab completion and the movement pad, on the
/// game screen against the fake engine
final class InputUITests: UITestCase {
    @MainActor
    private func openGame(_ arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments)
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        scrollTo(game, in: app)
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

    // What the audit's "Element has no description" is about: each element that can be hit and has no label, kept
    // with the run's attachments, as the audit's own message does not name it
    @MainActor
    private func noteUnlabelled(_ app: XCUIApplication, named name: String) {
        let unlabelled = app.descendants(matching: .any).allElementsBoundByIndex
            .filter { $0.exists && $0.isHittable && $0.label.isEmpty && $0.elementType != .other }
            .map { "\($0.elementType.rawValue) id='\($0.identifier)' \($0.frame)" }
        let note = XCTAttachment(string: unlabelled.joined(separator: "\n"))
        note.name = "unlabelled-" + name
        note.lifetime = .keepAlways
        add(note)
    }

    @MainActor
    private func logIn(_ app: XCUIApplication) {
        send(app, "Ann")
        // Else the next send can find the command field in the moment before the password's takes its place
        XCTAssertTrue(app.secureTextFields["Password"].waitForExistence(timeout: 10))
        send(app, "secret")
        XCTAssertTrue(app.textFields["Command"].waitForExistence(timeout: 10))
    }

    /// The pad shows only with no hardware keyboard attached, and the simulator reports the Mac's
    static let noHardwareKeyboard = ["-ignoreHardwareKeyboard", "YES"]

    /// Lowers the on-screen keyboard with the input line's button, as the movement pad shows only once it is down; a
    /// simulator with a hardware keyboard attached shows none, and so neither the button nor anything to lower
    @MainActor
    private func hideKeyboard(_ app: XCUIApplication) throws {
        // The line's own focus first, so a keyboard missing can only be one a hardware keyboard keeps down
        input(app).tap()
        guard app.keyboards.firstMatch.waitForExistence(timeout: 5) else {
            throw XCTSkip("No on-screen keyboard: this simulator has a hardware keyboard attached")
        }
        app.buttons["Hide the keyboard"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard is down")
    }

    // Probe only, not for merging: whether a swipe down the console scrolls it back with the keyboard down, and up
    @MainActor
    func testProbeSwipeWithTheKeyboardDownAndUp() throws {
        let app = openGame(Self.noHardwareKeyboard)
        logIn(app)
        send(app, "burst")
        XCTAssertTrue(app.staticTexts["Do you want to continue? (y/n)"].waitForExistence(timeout: 10))
        send(app, "burst")
        sleep(2)
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        let jump = app.buttons.matching(
            NSPredicate(
                format: "label == 'Jump to newest' OR label ENDSWITH ' new line' OR label ENDSWITH ' new lines'")
        ).firstMatch
        let named = app.scrollViews["console"]
        func probe(_ name: String, _ swipe: () -> Void) {
            let keyboardBefore = app.keyboards.firstMatch.exists
            swipe()
            let scrolled = jump.waitForExistence(timeout: 3)
            let keyboardAfter = app.keyboards.firstMatch.exists
            let result =
                "probe frame \(console.frame) named \(named.frame)  \(name): keyboard before \(keyboardBefore), scrolled back \(scrolled), keyboard after \(keyboardAfter)"
            print(result)
            let note = XCTAttachment(string: result + "\n" + app.debugDescription)
            note.name = "probe-" + name
            note.lifetime = .keepAlways
            add(note)
            screenshot(app, named: "probe-" + name)
            if jump.exists {
                jump.tap()
                sleep(1)
            }
        }
        input(app).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        print("probe frames: containing \(console.frame) \(console.identifier), named \(named.frame)")
        probe("up-named-swipeDown") { named.swipeDown() }
        input(app).tap()
        probe("up-named-swipeDown-velocity-slow") { named.swipeDown(velocity: .slow) }
        input(app).tap()
        probe("up-swipeDown") { console.swipeDown() }
        input(app).tap()
        probe("up-slowDrag") {
            let start = console.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            start.press(
                forDuration: 0.1, thenDragTo: console.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)))
        }
        input(app).tap()
        probe("up-appSwipeDown") { app.swipeDown() }
        try hideKeyboard(app)
        print("probe frames down: containing \(console.frame) \(console.identifier), named \(named.frame)")
        probe("down-named-swipeDown") { named.swipeDown() }
        probe("down-swipeDown") { console.swipeDown() }
        probe("down-slowDrag") {
            let start = console.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            start.press(
                forDuration: 0.1, thenDragTo: console.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)))
        }
    }

    @MainActor
    func testTheUpAndDownButtonsStepThroughTheHistory() throws {
        let app = openGame()
        logIn(app)
        send(app, "look")
        send(app, "score")
        XCTAssertTrue(app.buttons["Previous command"].isEnabled, "the history has the commands sent")
        app.buttons["Previous command"].tap()
        if !showsLine(app, "score") {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "history-field-tree"
            tree.lifetime = .keepAlways
            add(tree)
            XCTFail("the field holds \(input(app).value ?? "nothing")")
        }
        app.buttons["Previous command"].tap()
        XCTAssertTrue(showsLine(app, "look"), "the field holds \(input(app).value ?? "nothing")")
        app.buttons["Next command"].tap()
        app.buttons["Next command"].tap()
        XCTAssertFalse(app.buttons["Next command"].isEnabled, "back on the line being typed")
    }

    // Return ends a field's editing: the password field that the name brings must take the focus, keyboard and all, as
    // the player is about to type into it
    @MainActor
    func testReturnAfterTheNameLeavesThePasswordFieldFocused() throws {
        let app = openGame()
        let command = app.textFields["Command"]
        XCTAssertTrue(command.waitForExistence(timeout: 10))
        command.tap()
        command.typeText("Ann\n")
        let password = app.secureTextFields["Password"]
        XCTAssertTrue(password.waitForExistence(timeout: 10))
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: password)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the password field has the focus")
    }

    // A real game's echo off comes a round trip after the line that asked for it, once the line has its focus back
    @MainActor
    func testAPasswordAskedForLaterHasTheFocus() throws {
        let app = openGame()
        logIn(app)
        let command = app.textFields["Command"]
        // A screen of art a phone wraps first, then Aardwolf's answer for a new character, its password last
        command.typeText("burst\n")
        XCTAssertTrue(app.staticTexts["Do you want to continue? (y/n)"].waitForExistence(timeout: 10))
        command.typeText("newchar\n")
        let password = app.secureTextFields["Password"]
        XCTAssertTrue(password.waitForExistence(timeout: 10))
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: password)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the password field has the focus")
    }

    // Return ends a field's editing: the line that follows the password must take the focus back
    @MainActor
    func testReturnAfterThePasswordLeavesTheCommandLineFocused() throws {
        let app = openGame()
        send(app, "Ann")
        let password = app.secureTextFields["Password"]
        XCTAssertTrue(password.waitForExistence(timeout: 10))
        password.tap()
        password.typeText("secret\n")
        let command = app.textFields["Command"]
        XCTAssertTrue(command.waitForExistence(timeout: 10))
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: command)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the command line has the focus")
    }

    // Return ends a field's editing: the line keeps the focus to take the next command
    @MainActor
    func testReturnLeavesTheCommandLineFocused() throws {
        let app = openGame()
        logIn(app)
        send(app, "look")
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: app.textFields["Command"])
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the command line has the focus")
    }

    @MainActor
    func testTabCompletionSaysWhenNothingCompletes() throws {
        let app = openGame()
        logIn(app)
        input(app).typeText("zzz")
        app.buttons["Complete the word"].tap()
        XCTAssertTrue(app.staticTexts["No completion"].waitForExistence(timeout: 5))
    }

    /// Command-E while the history sheet is up cannot show the script library over it; the key and the title bar's
    /// button show it once the sheet has gone
    @MainActor
    func testTheScriptsButtonWorksAfterCommandEWasPressedOverTheHistory() throws {
        let app = openGame()
        logIn(app)
        send(app, "look")
        app.buttons["History"].tap()
        XCTAssertTrue(app.buttons["look"].firstMatch.waitForExistence(timeout: 10))
        app.typeKey("e", modifierFlags: .command)
        app.typeKey(.escape, modifierFlags: [])
        let scripts = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Scripts of")).firstMatch
        XCTAssertTrue(scripts.waitForExistence(timeout: 10))
        let triggers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Triggers")).firstMatch
        // The cover may come once the sheet has gone; the key and the button must each show it after
        if triggers.waitForExistence(timeout: 2) {
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(triggers.waitForNonExistence(timeout: 10))
        }
        app.typeKey("e", modifierFlags: .command)
        XCTAssertTrue(triggers.waitForExistence(timeout: 10), "the key, the swallowed ask leaving the menu live")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(triggers.waitForNonExistence(timeout: 10))
        scripts.tap()
        XCTAssertTrue(triggers.waitForExistence(timeout: 10), "the button")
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
        noteUnlabelled(app, named: "history-sheet")
        try auditOverKeyboard(app)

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

    // A phone has no gesture that lowers the keyboard, and the pad shows only once it is down; the line's buttons fit
    // the screen with Hide the keyboard among them, at the largest text size too
    @MainActor
    func testHideTheKeyboardLowersItAndShowsTheMovementPad() throws {
        for arguments in [[], Self.largestText] {
            let app = openGame(arguments + Self.noHardwareKeyboard)
            logIn(app)
            input(app).tap()
            guard app.keyboards.firstMatch.waitForExistence(timeout: 5) else {
                throw XCTSkip("No on-screen keyboard: this simulator has a hardware keyboard attached")
            }
            let window = app.windows.firstMatch.frame
            for name in ["Hide the keyboard", "Complete the word", "History", "Previous command", "Send"] {
                // By label: the keyboard's return key is a "Send" by identifier too
                let button = app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
                XCTAssertTrue(button.exists, "\(name) shows")
                XCTAssertTrue(window.contains(button.frame), "\(name) fits the screen: \(button.frame), \(arguments)")
                XCTAssertTrue(button.isHittable, "\(name) is clear of the keyboard, \(arguments)")
            }
            screenshot(app, named: "input-line-keyboard-up" + (arguments.isEmpty ? "" : "-largest-text"))
            app.buttons["Hide the keyboard"].tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard is down")
            XCTAssertTrue(app.otherElements["movementPad"].waitForExistence(timeout: 5), "the movement pad shows")
            XCTAssertFalse(app.buttons["Hide the keyboard"].exists, "the button goes with the keyboard")
            screenshot(app, named: "keyboard-hidden-movement-pad" + (arguments.isEmpty ? "" : "-largest-text"))
            try auditOverKeyboard(app)
            app.terminate()
        }
    }

    @MainActor
    func testTheMovementPadWalks() throws {
        let app = openGame(Self.noHardwareKeyboard)
        logIn(app)
        try hideKeyboard(app)
        let pad = app.otherElements["movementPad"]
        XCTAssertTrue(pad.waitForExistence(timeout: 5), "the pad shows with the keyboard down")
        screenshot(app, named: "movement-pad-swipe")
        try auditOverKeyboard(app)
        app.buttons["Movement pad design"].tap()
        app.buttons["Classic"].tap()
        app.buttons["Go north"].tap()
        screenshot(app, named: "movement-pad-classic")
        app.buttons["Previous command"].tap()
        XCTAssertTrue(showsLine(app, "n"), "the pad's word is sent as if typed")
    }

    @MainActor
    func testTheThumbPadWalksAgainAndThePadOverTheTextMoves() throws {
        let app = openGame(Self.noHardwareKeyboard)
        logIn(app)
        try hideKeyboard(app)
        let pad = app.otherElements["movementPad"]
        XCTAssertTrue(pad.waitForExistence(timeout: 5), "the pad shows with the keyboard down")
        app.buttons["Movement pad design"].tap()
        app.buttons["Thumb"].tap()
        app.buttons["Go east"].tap()
        let again = app.buttons["Go east again"]
        XCTAssertTrue(again.waitForExistence(timeout: 5))
        again.tap()
        screenshot(app, named: "movement-pad-thumb")
        app.buttons["Fold the movement pad"].tap()
        XCTAssertFalse(app.buttons["Go east"].waitForExistence(timeout: 2), "folded")
        app.buttons["Unfold the movement pad"].tap()
        XCTAssertTrue(app.buttons["Go east"].waitForExistence(timeout: 5))

        let bottom = pad.frame.minY
        app.buttons["Move the movement pad"].tap()
        app.buttons["Top left corner"].tap()
        XCTAssertLessThan(pad.frame.minY, bottom, "the pad went up over the text")
        screenshot(app, named: "movement-pad-over-text-top-left")
        try app.performAccessibilityAuditByType()
    }

    @MainActor
    func testThePadOverTheTextGoesUnderTheLineWhileTheMapIsInFront() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "a phone's map in front")
        let app = openGame(Self.noHardwareKeyboard)
        logIn(app)
        try hideKeyboard(app)
        let pad = app.otherElements["movementPad"]
        XCTAssertTrue(pad.waitForExistence(timeout: 5), "the pad shows with the keyboard down")
        let overText = pad.frame
        app.navigationBars.buttons["Map"].tap()
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 5))
        XCTAssertTrue(pad.isHittable, "the map in front leaves the pad usable")
        XCTAssertNotEqual(pad.frame, overText, "the pad moved from over the text to under the input line")
        screenshot(app, named: "movement-pad-under-map")
    }

    @MainActor
    func testTheRoomExitsPadHasEveryKeyWhileTheMapDoesNotKnowTheRoom() throws {
        let app = openGame(Self.noHardwareKeyboard)
        logIn(app)
        try hideKeyboard(app)
        XCTAssertTrue(
            app.otherElements["movementPad"].waitForExistence(timeout: 5), "the pad shows with the keyboard down")
        app.buttons["Movement pad design"].tap()
        app.buttons["Room exits"].tap()
        XCTAssertTrue(app.buttons["Go north-east"].waitForExistence(timeout: 5), "the fake game has no map")
        for label in ["Show all twelve directions", "Show all eight directions", "Show only this room's exits"] {
            XCTAssertFalse(app.buttons[label].exists, "no switch while the room is not known")
        }
        screenshot(app, named: "movement-pad-room-exits")
        try app.performAccessibilityAuditByType()
    }

    @MainActor
    func testTheInputAreaAtTheLargestTextSizeAndRightToLeft() throws {
        for (name, arguments) in [("largest-text", Self.largestText), ("right-to-left", Self.rightToLeft)] {
            let app = openGame(arguments + Self.noHardwareKeyboard)
            logIn(app)
            let window = app.windows.firstMatch.frame
            XCTAssertGreaterThan(input(app).frame.width, window.width / 2, "the line's buttons leave the field room")
            try hideKeyboard(app)
            let strip = app.buttons["Swipe to walk, tap for every way"]
            if strip.waitForExistence(timeout: 5) {
                XCTAssertTrue(window.contains(strip.frame), "the pad fits the screen: \(strip.frame)")
                screenshot(app, named: "movement-pad-" + name)
                try auditOverKeyboard(app)
            }
            send(app, "look")
            app.buttons["History"].tap()
            XCTAssertTrue(app.navigationBars["Command history"].waitForExistence(timeout: 10))
            screenshot(app, named: "history-sheet-" + name)
            try auditOverKeyboard(app)
        }
    }
}
