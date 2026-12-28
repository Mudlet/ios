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

    /// Finding 4: which of an empty line, the map beside the text and a login keeps Escape from the open games' list
    @MainActor
    func testFEscapeFromTheOpenGames() throws {
        for (sideways, login, typed) in [
            (false, false, false), (false, false, true), (true, false, false), (true, false, true),
            (false, true, false), (true, true, false), (true, true, true),
        ] {
            let app = try start(Self.lastingKeyboard, sideways: sideways)
            play(app)
            if login {
                send(app, "Ann")
                send(app, "secret")
            }
            let line = app.textFields["Command"]
            line.tap()
            Thread.sleep(forTimeInterval: 1)
            if typed { app.pressKey("l") }
            Thread.sleep(forTimeInterval: 1)
            note(app, "before")
            let what = "sideways \(sideways) login \(login) typed \(typed)"
            app.pressKey("c", modifierFlags: [.command, .option])
            let list = app.collectionViews["gameSwitcher"]
            let other = app.buttons["Open another game"].firstMatch
            let opened = other.waitForExistence(timeout: 8)
            Thread.sleep(forTimeInterval: 1)
            note(app, "list")
            app.pressKey(.escape)
            let gone = other.waitForNonExistence(timeout: 4)
            print("walk: ESC", what, "opened", opened, "gone", gone, "list", list.exists)
            if !gone {
                app.pressKey(.downArrow)
                note(app, "after down")
                app.pressKey(.escape)
                print("walk: ESC after an arrow", what, "gone", other.waitForNonExistence(timeout: 4))
            }
            XCTAssertTrue(gone, what)
            app.terminate()
        }
    }

    /// Findings 3, 8 and 9: a second window, the Window menu and the menu bar
    @MainActor
    func testGWindowsAndMenus() throws {
        let app = try start(sideways: true)
        play(app)
        hideKeys(app)
        at(full / 2, 1).press(forDuration: 0.05, thenDragTo: at(full / 2, 120))
        shot("menu-bar")
        at(742, 16).tap()
        shot("window-menu")
        at(790, 339).tap()
        Thread.sleep(forTimeInterval: 5)
        shot("another-window")
        
    }
}
