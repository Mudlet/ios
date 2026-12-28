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

    /// The whole session, with a tap on the line only where the keyboard did not get there
    @MainActor
    func testAKeyboardAlone() throws {
        let app = try start(Self.lastingKeyboard, sideways: true)
        Thread.sleep(forTimeInterval: 3)
        func press(_ key: XCUIKeyboardKey, _ name: String) {
            app.pressKey(key)
            Thread.sleep(forTimeInterval: 1)
            shot(name)
            note(app, name)
        }
        func pressWith(_ held: XCUIElement.KeyModifierFlags, _ key: String, _ name: String) {
            app.pressKey(key, modifierFlags: held)
            Thread.sleep(forTimeInterval: 1.5)
            shot(name)
            note(app, name)
        }
        func inTheLine(_ when: String) {
            let has = NSPredicate(format: "hasKeyboardFocus == true").evaluate(with: line(app))
            print("walk: line has the keyboard", when, has)
            if !has { line(app).tap(); Thread.sleep(forTimeInterval: 1) }
        }
        app.pressKey(.downArrow)
        app.pressKey(.downArrow)
        app.pressKey(.return)
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        app.pressKey("a")
        press(.tab, "opened-then-a-and-tab")
        inTheLine("after opening a game")
        for answer in ["Ann\n", "secret\n", "look\n"] {
            line(app).typeText(answer)
            Thread.sleep(forTimeInterval: 1)
        }
        shot("played")
        inTheLine("after playing")
        pressWith([.command, .option], "f", "map-search")
        app.typeText("hall")
        press(.escape, "map-search-escape")
        inTheLine("after the map's search")
        pressWith(.command, "f", "text-search")
        app.typeText("welcome")
        press(.escape, "text-search-escape")
        inTheLine("after the text's search")
        pressWith(.command, "e", "scripts")
        press(.downArrow, "scripts-down")
        press(.return, "scripts-return")
        press(.downArrow, "scripts-down-2")
        press(.return, "scripts-return-2")
        press(.escape, "scripts-escape")
        press(.escape, "scripts-escape-2")
        if app.buttons["Done"].exists {
            print("walk: the scripts are still up after Escape")
            app.buttons["Done"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 2)
        }
        inTheLine("after the scripts")
        pressWith(.command, "p", "settings")
        press(.downArrow, "settings-down")
        press(.return, "settings-return")
        press(.escape, "settings-escape")
        if app.navigationBars["Settings"].exists {
            print("walk: the settings are still up after Escape")
            app.buttons["Close"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 2)
        }
        inTheLine("after the settings")
        pressWith([.command, .option], "c", "open-games")
        press(.escape, "open-games-escape")
        inTheLine("after the open games")
        pressWith(.control, "r", "history")
        press(.escape, "history-escape")
        inTheLine("after the history")
        pressWith([.command, .shift], "h", "help")
        press(.escape, "help-escape")
        if app.navigationBars["Help and about"].exists { print("walk: help is still up after Escape") }
        if app.buttons["Done"].exists { app.buttons["Done"].firstMatch.tap() }
        Thread.sleep(forTimeInterval: 2)
        inTheLine("after help")
        pressWith(.command, "d", "disconnect")
        inTheLine("after disconnecting")
        pressWith(.command, "r", "reconnect")
        inTheLine("after reconnecting")
    }

    /// iPadOS 26's menu bar: each of its menus, opened by where it is
    @MainActor
    func testTheMenuBar() throws {
        let app = try start(Self.lastingKeyboard, sideways: true)
        Thread.sleep(forTimeInterval: 2)
        for (name, menus) in [("start", ["File", "Edit", "View", "Game"]), ("game", ["Game", "Edit", "Window", "Help"])] {
            if name == "game" { play(app) }
            for menu in menus {
                at(full / 2, 1).press(forDuration: 0.05, thenDragTo: at(full / 2, 120))
                Thread.sleep(forTimeInterval: 1)
                let places: [String: CGFloat] = ["File": 506, "Edit": 556, "View": 610, "Game": 671, "Window": 742, "Help": 809]
                at(places[menu]!, 16).tap()
                shot(name + "-" + menu)
                at(1000, 700).tap()
                Thread.sleep(forTimeInterval: 1)
            }
        }
    }

    /// Another window of the app, by the menu bar, with the same game in both
    @MainActor
    func testTwoWindows() throws {
        let app = try start(sideways: true)
        play(app)
        send(app, "Ann")
        send(app, "secret")
        line(app).tap()
        line(app).typeText("half")
        app.pressKey("n", modifierFlags: [.command, .shift])
        shot("shift-command-n")
        app.keyboards.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'hide'")).firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        at(full / 2, 1).press(forDuration: 0.05, thenDragTo: at(full / 2, 120))
        Thread.sleep(forTimeInterval: 1)
        at(506, 16).tap()
        shot("file-menu")
        let new = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'new window'")).firstMatch
        let boards = Self.board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'new window'"))
            .firstMatch
        print("walk: new window in the app", new.exists, "in the board", boards.exists)
        if new.exists { new.tap() } else if boards.exists { boards.tap() } else { return }
        Thread.sleep(forTimeInterval: 4)
        shot("two-windows")
        print("walk: windows", app.windows.count, app.windows.allElementsBoundByIndex.map(\.frame))
        let row = listedGame(app, "Abandoned Realms")
        if row.isHittable { row.tap() }
        shot("the-same-game-in-both")
        note(app, "two windows")
    }

    /// The wheel and a drag over the text, with no on-screen keyboard over it
    @MainActor
    func testPointerOnTheText() throws {
        let app = try start(["-uiTestScreen", "gameScriptWindows"] + Self.lastingKeyboard, sideways: true)
        XCTAssertTrue(app.buttons["say hello"].waitForExistence(timeout: 30))
        for n in 1...40 { line(app).tap(); line(app).typeText("say line \(n)\n") }
        shot("many-lines")
        at(300, 450).hover()
        at(300, 450).scroll(byDeltaX: 0, deltaY: 200)
        shot("wheel-up")
        at(300, 450).scroll(byDeltaX: 0, deltaY: -900)
        shot("wheel-down")
        at(60, 400).click(forDuration: 0.2, thenDragTo: at(300, 520))
        shot("dragged-over-text")
        at(100, 450).rightClick()
        shot("right-click-selection")
        app.pressKey(.escape)
        shot("right-click-escape")
        app.pressKey("c", modifierFlags: .command)
        line(app).click()
        line(app).typeText("typed ")
        app.pressKey("v", modifierFlags: .command)
        shot("copied-and-pasted")
        note(app, "copied and pasted")
        line(app).doubleTap()
        shot("line-double-click")
        line(app).rightClick()
        shot("right-click-line")
    }

    @MainActor
    func testPointerOnAMap() throws {
        let app = try start(["-uiTestScreen", "mapCorner"], sideways: true)
        Thread.sleep(forTimeInterval: 3)
        shot("map-corner-beside")
        let map = app.descendants(matching: .any)["Map of the game"].firstMatch
        guard map.waitForExistence(timeout: 10) else { return print("walk: no map beside the text") }
        let middle = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let began = Date()
        middle.rightClick()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Walk here'")).firstMatch
        print("walk: a room's card", card.waitForExistence(timeout: 10), Date().timeIntervalSince(began))
        shot("right-click-room")
        middle.scroll(byDeltaX: 0, deltaY: 120)
        shot("wheel")
        middle.click(forDuration: 0.2, thenDragTo: map.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)))
        shot("dragged")
    }

    /// A photograph dragged from the Photos app onto the game's text, and onto the start screen
    @MainActor
    func testAPictureDraggedIn() throws {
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
        shot("photos")
        print("walk: photos", photos.images.allElementsBoundByIndex.prefix(12).map { "\($0.label) \($0.frame)" })
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        shot("over-photos")
        let edge = (full - app.frame.width) / 2
        let inSight = photos.images.allElementsBoundByIndex.first {
            $0.frame.minX > edge + app.frame.width + 10 && $0.frame.width > 40 && $0.frame.maxX < full
                || $0.frame.maxX < edge - 10 && $0.frame.width > 40 && $0.frame.minX >= 0
        }
        guard let inSight else { return print("walk: no picture beside the window") }
        let from = inSight.frame
        at(from.midX, from.midY).press(
            forDuration: 1.2, thenDragTo: at(edge + app.frame.width / 2, app.frame.height / 2),
            withVelocity: .slow, thenHoldForDuration: 1)
        shot("dropped")
        print("walk: alerts", app.alerts.allElementsBoundByIndex.map(\.label), app.alerts.staticTexts.allElementsBoundByIndex.map(\.label))
    }
}
