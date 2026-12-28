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
        let hide = app.keyboards.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'hide' OR label CONTAINS[c] 'dismiss'"))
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
        let hide = app.keyboards.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'hide' OR label CONTAINS[c] 'dismiss'"))
            .firstMatch
        if hide.exists { hide.tap() }
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// What is typed with the scripts, help or the settings over the game: is it the game's?
    @MainActor
    func testATypedOverTheGame() throws {
        let app = try inAGame()
        for (key, held, name) in [
            ("e", XCUIElement.KeyModifierFlags.command, "scripts"), ("h", [.shift, .command], "help"),
            ("p", .command, "settings"),
        ] {
            line(app).tap()
            Thread.sleep(forTimeInterval: 1)
            app.pressKey(key, modifierFlags: held)
            Thread.sleep(forTimeInterval: 2.5)
            for letter in ["l", "o", "o", "k"] { app.pressKey(letter) }
            Thread.sleep(forTimeInterval: 1)
            print("walk: over the game,", name, "the line has '\(value(app))'")
            shot(name + "-typed")
            app.pressKey(.return)
            Thread.sleep(forTimeInterval: 1)
            print("walk: after Return,", name, "the line has '\(value(app))'")
            shot(name + "-return")
            for n in 1...3 {
                guard !line(app).isHittable else { break }
                app.pressKey(.escape)
                Thread.sleep(forTimeInterval: 1.5)
                print("walk: Escape", n, name, "back in the game", line(app).isHittable)
            }
            for word in ["Done", "Close"] where !line(app).isHittable && app.buttons[word].exists {
                app.buttons[word].firstMatch.tap()
                Thread.sleep(forTimeInterval: 1.5)
            }
            shot(name + "-after")
            print("walk: after", name, "the line has '\(value(app))', rooms looked at",
                app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'The Square'")).count)
        }
    }

    /// How many times Escape is pressed to be back in the line
    @MainActor
    func testBEscapes() throws {
        let app = try inAGame()
        for (key, held, name) in [
            ("c", XCUIElement.KeyModifierFlags([.option, .command]), "open games"), ("r", .control, "history"),
            ("f", .command, "text search"), ("f", [.option, .command], "room search"),
        ] {
            line(app).tap()
            Thread.sleep(forTimeInterval: 1)
            app.pressKey(key, modifierFlags: held)
            Thread.sleep(forTimeInterval: 2.5)
            shot(name)
            let has = NSPredicate(format: "hasKeyboardFocus == true")
            print("walk: opened", name, "line has the keyboard", has.evaluate(with: line(app)))
            for n in 1...3 {
                app.pressKey(.escape)
                Thread.sleep(forTimeInterval: 1.5)
                let back = has.evaluate(with: line(app))
                print("walk:", name, "Escape", n, "line has the keyboard", back, "hittable", line(app).isHittable)
                shot("\(name)-escape-\(n)")
                if back { break }
            }
        }
    }

    /// A game opened with the keys alone, then typed in
    @MainActor
    func testCOpenedWithTheKeys() throws {
        let app = try start(Self.lastingKeyboard, sideways: true)
        Thread.sleep(forTimeInterval: 4)
        for n in 1...4 {
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 1)
            shot("down-\(n)")
        }
        app.pressKey(.return)
        print("walk: opened", app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        for letter in ["a", "n", "n"] { app.pressKey(letter) }
        Thread.sleep(forTimeInterval: 1)
        shot("typed")
        print("walk: typed in the game opened with the keys: '\(value(app))'")
    }

    @MainActor
    func testDTheWheelAndADrag() throws {
        let app = try start(["-uiTestScreen", "gameScriptWindows"], sideways: true)
        XCTAssertTrue(app.buttons["say hello"].waitForExistence(timeout: 30))
        for n in 1...40 { line(app).tap(); line(app).typeText("say line \(n)\n") }
        hideKeys(app)
        shot("many-lines")
        at(300, 450).scroll(byDeltaX: 0, deltaY: 200)
        shot("wheel-up")
        at(300, 450).scroll(byDeltaX: 0, deltaY: -900)
        shot("wheel-down")
        at(20, 400).click(forDuration: 0.2, thenDragTo: at(60, 520))
        shot("dragged-over-text")
        at(40, 450).rightClick()
        shot("right-click-selection")
    }

    /// Another window by the menu bar's Window menu, the same game in both, and typed in both
    @MainActor
    func testETwoWindows() throws {
        let app = try start(sideways: true)
        play(app)
        send(app, "Ann")
        send(app, "secret")
        line(app).tap()
        line(app).typeText("half")
        hideKeys(app)
        at(full / 2, 1).press(forDuration: 0.05, thenDragTo: at(full / 2, 120))
        Thread.sleep(forTimeInterval: 1)
        at(742, 16).tap()
        Thread.sleep(forTimeInterval: 1)
        at(790, 339).tap()
        Thread.sleep(forTimeInterval: 5)
        shot("another-window")
        print("walk: windows", app.windows.count, app.windows.allElementsBoundByIndex.map(\.frame))
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).allElementsBoundByIndex
            .first { $0.isHittable }
        row?.tap()
        Thread.sleep(forTimeInterval: 3)
        shot("the-same-game-in-both")
        at(full / 2, 1).press(forDuration: 0.05, thenDragTo: at(full / 2, 120))
        Thread.sleep(forTimeInterval: 1)
        at(742, 16).tap()
        shot("window-menu")
    }

    /// A photograph dragged from the Photos app onto the game's text, and onto the start screen
    @MainActor
    func testZAPictureDraggedIn() throws {
        let app = try start(["-uiTestScreen", "gameScriptWindows"], sideways: true)
        XCTAssertTrue(app.buttons["say hello"].waitForExistence(timeout: 30))
        resize(app, to: 700, 760)
        shot("window")
        let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
        photos.launch()
        Thread.sleep(forTimeInterval: 5)
        for word in ["Continue", "Not Now", "Get Started"] where photos.buttons[word].exists {
            photos.buttons[word].tap()
            Thread.sleep(forTimeInterval: 2)
        }
        let no = Self.board.alerts.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        if no.waitForExistence(timeout: 5) { no.tap() }
        Thread.sleep(forTimeInterval: 1)
        shot("photos")
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        shot("over-photos")
        let edge = (full - app.frame.width) / 2
        // The waterfall at the top right, as run 52211660610's pictures have it
        at(1090, 180).press(
            forDuration: 1.2, thenDragTo: at(edge + app.frame.width / 2, app.frame.height / 2),
            withVelocity: .slow, thenHoldForDuration: 1)
        shot("dropped")
        at(1090, 180).press(
            forDuration: 1.2, thenDragTo: at(edge + app.frame.width / 2, 250), withVelocity: .slow, thenHoldForDuration: 3)
        shot("dropped-again")
        app.activate()
        for _ in 0..<3 where app.frame.width < full { resize(app, to: full) }
        print("walk: alerts", app.alerts.allElementsBoundByIndex.map(\.label), app.alerts.staticTexts.allElementsBoundByIndex.map(\.label))
    }
}
