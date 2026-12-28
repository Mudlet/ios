import XCTest

/// Probe, not to merge: the app as a player goes about it on an iPad, photographed
final class IPadWalkUITests: UITestCase {
    @MainActor static let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var n = 0

    @MainActor
    private func start(_ arguments: [String] = [], sideways: Bool = false) throws -> XCUIApplication {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        continueAfterFailure = true
        XCUIDevice.shared.orientation = sideways ? .landscapeLeft : .portrait
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch(arguments)
        fill(app)
        return app
    }

    @MainActor
    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.2)
        n += 1
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = String(format: "walk-%@-%02d-%@", String(self.name.split(separator: " ").last!.dropLast()), n, name)
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The window's left edge, which the app does not know: its own frame begins at 0
    private var left: CGFloat = 0

    /// The window's lower right corner dragged so that it is about this large
    @MainActor
    private func resize(_ app: XCUIApplication, to width: CGFloat, _ height: CGFloat? = nil) {
        let screen = Self.board.coordinate(withNormalizedOffset: .zero)
        // The corner has no handle while the keyboard is up
        let hide = app.keyboards.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] 'hide' OR label CONTAINS[c] 'dismiss'")
        )
        .firstMatch
        if hide.exists {
            hide.tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
        print("walk: keyboard up \(app.keyboards.firstMatch.exists)")
        let before = app.frame.size
        for edge in [left, (full - before.width) / 2, 0] {
            screen.withOffset(CGVector(dx: edge + before.width - 6, dy: before.height - 6)).press(
                forDuration: 0.3,
                thenDragTo: screen.withOffset(CGVector(dx: edge + width - 6, dy: (height ?? before.height) - 6)),
                withVelocity: .slow, thenHoldForDuration: 0.4)
            Thread.sleep(forTimeInterval: 2)
            left = edge
            print("walk: edge \(edge) asked \(width), was \(before), now \(app.frame)")
            if app.frame.size != before { return }
        }
    }

    /// The screen's width as it is held: the board's own frame is an upright one's
    @MainActor private var full: CGFloat {
        let size = Self.board.frame.size
        return XCUIDevice.shared.orientation.isLandscape ? max(size.width, size.height) : min(size.width, size.height)
    }

    /// A window an earlier test left small fills the screen again
    @MainActor
    private func fill(_ app: XCUIApplication) {
        guard app.frame.width < full else { return }
        Self.board.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: full / 2, dy: 30)).doubleTap()
        Thread.sleep(forTimeInterval: 2)
        print("walk: filled \(app.frame) of \(Self.board.frame)")
    }

    @MainActor
    private func tap(_ element: XCUIElement, _ what: String) {
        guard element.waitForExistence(timeout: 8) else {
            XCTFail("no \(what)")
            return shot("missing-" + what)
        }
        element.tap()
    }

    @MainActor
    private func button(_ app: XCUIApplication, _ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    @MainActor
    private func play(_ app: XCUIApplication, _ name: String = "Abandoned Realms") {
        app.tapUncovered(listedGame(app, name))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func line(_ app: XCUIApplication) -> XCUIElement {
        app.textFields["Command"].exists ? app.textFields["Command"] : app.secureTextFields["Password"]
    }

    @MainActor
    private func send(_ app: XCUIApplication, _ text: String) {
        let line = self.line(app)
        line.tap()
        line.typeText(text + "\n")
        Thread.sleep(forTimeInterval: 1)
    }

    /// What has the keyboard, and what is there of the words typed
    @MainActor
    private func note(_ app: XCUIApplication, _ what: String) {
        let has = NSPredicate(format: "hasKeyboardFocus == true")
        let focused = app.descendants(matching: .any).matching(has).allElementsBoundByIndex.map {
            "\($0.elementType.rawValue) '\($0.label)' '\($0.value ?? "")'"
        }
        print("walk: \(what): \(app.frame.size) state \(app.state.rawValue) focus \(focused)")
    }

    @MainActor
    private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        Self.board.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    @MainActor
    private func value(_ app: XCUIApplication) -> String { app.textFields["Command"].value as? String ?? "none" }

    /// Logged in, with the line empty and the keyboard in it
    @MainActor
    private func inAGame() throws -> XCUIApplication {
        let app = try start(Self.lastingKeyboard, sideways: true)
        play(app)
        send(app, "Ann")
        send(app, "secret")
        line(app).tap()
        Thread.sleep(forTimeInterval: 1)
        return app
    }

    @MainActor
    private func hideKeys(_ app: XCUIApplication) {
        let hide = app.keyboards.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] 'hide' OR label CONTAINS[c] 'dismiss'")
        )
        .firstMatch
        if hide.exists { hide.tap() }
        Thread.sleep(forTimeInterval: 1.5)
    }

    @MainActor
    private func keys(_ app: XCUIApplication, _ what: String) {
        let ids = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH 'keys:'")).allElementsBoundByIndex
            .map(\.identifier)
        let has = NSPredicate(format: "hasKeyboardFocus == true")
        let focused = app.descendants(matching: .any).matching(has).allElementsBoundByIndex.prefix(3).map {
            "\($0.elementType.rawValue) '\($0.label.prefix(40))'"
        }
        print("walk: KEYS \(what): \(Set(ids)) AX \(focused)")
    }

    @MainActor
    private func over(_ app: XCUIApplication, _ what: String, _ up: XCUIElement) {
        XCTAssertTrue(up.waitForExistence(timeout: 8), what)
        Thread.sleep(forTimeInterval: 1.5)
        keys(app, what + " up")
        app.pressKey(.escape)
        var gone = up.waitForNonExistence(timeout: 3)
        print("walk: ESC \(what) gone \(gone)")
        if !gone {
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 0.5)
            keys(app, what + " after down")
            app.pressKey(.escape)
            gone = up.waitForNonExistence(timeout: 3)
            print("walk: ESC after an arrow \(what) gone \(gone)")
        }
        Thread.sleep(forTimeInterval: 1)
        keys(app, what + " closed")
    }

    @MainActor
    func testHWhoHasTheKeys() throws {
        for (sideways, tries) in [(true, [0, 1, 2, 3, 4]), (false, [0, 2, 3, 4])] {
            for number in tries {
                let app = try start(Self.lastingKeyboard + ["-coverTry", String(number)], sideways: sideways)
                play(app)
                app.textFields["Command"].tap()
                Thread.sleep(forTimeInterval: 1)
                let what = "sideways \(sideways) try \(number)"
                keys(app, what + " before")
                app.pressKey("c", modifierFlags: [.command, .option])
                over(app, what + " games", app.buttons["Open another game"].firstMatch)
                if sideways {
                    app.pressHelpKey()
                    over(app, what + " help", app.navigationBars["Help and about"])
                }
                // Where one arrow goes from the start
                app.pressKey("c", modifierFlags: [.command, .option])
                Thread.sleep(forTimeInterval: 2)
                app.pressKey(.downArrow)
                Thread.sleep(forTimeInterval: 0.5)
                keys(app, what + " one down")
                app.terminate()
            }
        }
    }

    @MainActor
    func testICertificate() throws {
        for (rows, number) in [(false, 0), (false, 3), (true, 0), (true, 2), (true, 3), (true, 4)] {
            for escape in [true, false] {
                let app = try start(
                    ["-uiTestScreen", "gameRefusedCertificateAsTyped", "-coverTry", String(number)]
                        + (rows ? ["-coverRows", "YES"] : []) + Self.lastingKeyboard)
                let what = "certificate rows \(rows) try \(number)"
                app.textFields["Command"].tap()
                app.pressKey("x")
                Thread.sleep(forTimeInterval: 1)
                app.pressKey(.return)
                let question = app.navigationBars["Certificate"]
                XCTAssertTrue(question.waitForExistence(timeout: 10))
                Thread.sleep(forTimeInterval: 3)
                keys(app, what + " up")
                if escape {
                    app.pressKey(.escape)
                    print("walk: ESC \(what) gone \(question.waitForNonExistence(timeout: 3))")
                } else {
                    for step in 1...8 {
                        app.pressKey(.downArrow)
                        Thread.sleep(forTimeInterval: 0.4)
                        keys(app, what + " down \(step)")
                        if [2, 8].contains(step) { shot("certificate-\(rows)-\(number)-\(step)") }
                    }
                    app.pressKey(.return)
                    print("walk: RETURN \(what) gone \(question.waitForNonExistence(timeout: 3))")
                }
                keys(app, what + " end")
                app.terminate()
            }
        }
    }
}
