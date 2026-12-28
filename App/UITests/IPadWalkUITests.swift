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

    // MARK: Beside another app

    /// A game with a script's windows: half a command typed, its window made smaller and larger, another app opened
    /// over it and beside it, then back
    @MainActor
    func testWindows() throws {
        let app = try start(["-uiTestScreen", "gameScriptWindows"], sideways: true)
        XCTAssertTrue(app.buttons["say hello"].waitForExistence(timeout: 30))
        line(app).tap()
        line(app).typeText("half a comm")
        shot("typed")
        note(app, "typed")
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        Thread.sleep(forTimeInterval: 3)
        shot("another-app")
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        shot("back")
        note(app, "back from another app")
        resize(app, to: 760, 700)
        shot("window")
        note(app, "in a window")
        settings.activate()
        Thread.sleep(forTimeInterval: 3)
        shot("another-app-beside")
        note(app, "behind another app")
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        shot("in-front-again")
        note(app, "in front again")
        line(app).tap()
        line(app).typeText("and")
        shot("keyboard-in-a-window")
        note(app, "typed on in a window")
        resize(app, to: 560)
        shot("smaller")
        note(app, "smaller")
        resize(app, to: 390, 520)
        shot("smallest")
        note(app, "smallest")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 4)
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        shot("from-home")
        note(app, "from home")
        resize(app, to: 1100, 810)
        shot("large-again")
        note(app, "large again")
        settings.terminate()
    }

    /// The scripts, an item with a change in it, as the window goes from beside to one column and back
    @MainActor
    func testScriptsInAWindow() throws {
        let app = try start(["-uiTestScreen", "scriptsWorkbenchItem"], sideways: true)
        let lua = app.textViews["Lua"].firstMatch
        XCTAssertTrue(lua.waitForExistence(timeout: 30))
        lua.tap()
        lua.typeText("-- half\n")
        shot("typed")
        for (width, name) in [(CGFloat(760), "window"), (560, "smaller"), (390, "narrow"), (1100, "large")] {
            resize(app, to: width)
            shot(name)
            note(app, name)
            print("walk: lua kept", app.textViews.matching(NSPredicate(format: "value CONTAINS '-- half'")).count)
        }
    }

    // MARK: A trackpad

    @MainActor
    func testPointerOnTheStartScreen() throws {
        let app = try start(sideways: true)
        let game = listedGame(app, "Abandoned Realms")
        game.hover()
        shot("hover-game")
        game.rightClick()
        shot("right-click-game")
        app.pressKey(.escape)
        play(app)
        let open = button(app, "Abandoned Realms")
        if open.exists {
            open.rightClick()
            shot("right-click-open-game")
        }
    }

    @MainActor
    func testPointerInAGame() throws {
        let app = try start(["-uiTestScreen", "gameScriptWindows"], sideways: true)
        XCTAssertTrue(app.buttons["say hello"].waitForExistence(timeout: 30))
        for name in ["Map", "Game"] {
            app.navigationBars.buttons[name].firstMatch.hover()
            shot("hover-" + name)
        }
        app.buttons["say hello"].hover()
        shot("hover-script-button")
        app.buttons["say hello"].rightClick()
        shot("right-click-script-button")
        app.pressKey(.escape)
        let text = app.staticTexts["Welcome to Fake MUD!"].firstMatch
        text.hover()
        shot("hover-text")
        text.rightClick()
        shot("right-click-text")
        app.pressKey(.escape)
        line(app).rightClick()
        shot("right-click-line")
        app.pressKey(.escape)
        for name in ["History", "Send"] where app.buttons[name].exists {
            app.buttons[name].firstMatch.rightClick()
            shot("right-click-" + name)
            app.pressKey(.escape)
        }
        for n in 1...30 { send(app, "say line \(n)") }
        shot("many-lines")
        let console = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
        console.scroll(byDeltaX: 0, deltaY: 300)
        shot("wheel-up")
        console.scroll(byDeltaX: 0, deltaY: -600)
        shot("wheel-down")
        console.click(
            forDuration: 0.2,
            thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
        shot("dragged-over-text")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).rightClick()
        shot("right-click-selection")
        app.pressKey(.escape)
        line(app).click()
        note(app, "clicked the line")
        line(app).typeText("over the selection")
        shot("typed-with-a-selection")
    }

    @MainActor
    func testPointerOnAMap() throws {
        let app = try start(["-uiTestScreen", "mapDrawn"], sideways: true)
        let map = app.descendants(matching: .any)["Map of the game"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 30))
        shot("map")
        let middle = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.hover()
        shot("hover-room")
        middle.rightClick()
        shot("right-click-room")
        app.pressKey(.escape)
        middle.scroll(byDeltaX: 0, deltaY: 120)
        shot("wheel")
        middle.click(forDuration: 0.2, thenDragTo: map.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)))
        shot("dragged")
    }

    @MainActor
    func testPointerInLists() throws {
        for (screen, row, name) in [
            ("scripts", "Triggers", "scripts"), ("history", "", "history"), ("packages", "Generic Mapper", "packages"),
            ("switcher", "Abandoned", "switcher"), ("errorConsole", "", "errors"), ("variables", "", "variables"),
        ] {
            let app = try start(["-uiTestScreen", screen], sideways: true)
            let found =
                row.isEmpty
                ? app.cells.element(boundBy: 1) : button(app, row)
            guard found.waitForExistence(timeout: 30) else {
                print("walk: no row in", screen)
                shot(name + "-no-row")
                continue
            }
            found.hover()
            shot(name + "-hover")
            found.rightClick()
            shot(name + "-right-click")
        }
    }

    // MARK: A hardware keyboard alone

    @MainActor
    func testAKeyboardAlone() throws {
        let app = try start(Self.lastingKeyboard, sideways: true)
        Thread.sleep(forTimeInterval: 3)
        shot("start")
        note(app, "start")
        func press(_ key: XCUIKeyboardKey, _ name: String) {
            let held: XCUIElement.KeyModifierFlags = []
            app.pressKey(key, modifierFlags: held)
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
        press(.downArrow, "down")
        press(.downArrow, "down-2")
        for n in 1...8 where !app.staticTexts["Welcome to Fake MUD!"].exists {
            app.pressKey(.return)
            if app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 4) { break }
            press(.downArrow, "down-on-\(n)")
        }
        shot("in-the-game")
        note(app, "in the game")
        app.typeText("Ann\n")
        app.typeText("secret\n")
        app.typeText("look\n")
        Thread.sleep(forTimeInterval: 1)
        shot("played")
        note(app, "played")
        pressWith([.command, .option], "f", "map-search")
        app.typeText("hall")
        press(.return, "map-search-found")
        press(.escape, "map-search-escaped")
        note(app, "after the map's search")
        pressWith(.command, "e", "scripts")
        press(.downArrow, "scripts-down")
        press(.return, "scripts-return")
        pressWith(.command, "[", "scripts-back")
        press(.escape, "scripts-escape")
        if app.buttons["Done"].exists { print("walk: the scripts are still up"); app.buttons["Done"].firstMatch.tap() }
        Thread.sleep(forTimeInterval: 2)
        note(app, "after the scripts")
        pressWith(.command, "p", "settings")
        press(.downArrow, "settings-down")
        press(.escape, "settings-escape")
        note(app, "after the settings")
        if !line(app).isHittable, app.buttons["Close"].exists { app.buttons["Close"].firstMatch.tap() }
        pressWith([.command, .option], "c", "open-games")
        press(.escape, "open-games-escape")
        pressWith(.control, "r", "history")
        press(.escape, "history-escape")
        app.typeText("north")
        shot("typed-after-all")
        note(app, "typed after all")
        pressWith(.command, "d", "disconnect")
        press(.tab, "tab")
        press(.return, "return")
        pressWith(.command, "r", "reconnect")
    }

    /// The list iPadOS shows as Command is held, on the start screen, in a game and in the scripts
    @MainActor
    func testTheListOfShortcuts() throws {
        for (screen, name) in [("", "start"), ("gameScriptWindows", "game"), ("scripts", "scripts")] {
            let app = try start(Self.lastingKeyboard + (screen.isEmpty ? [] : ["-uiTestScreen", screen]), sideways: true)
            Thread.sleep(forTimeInterval: 4)
            XCUIElement.perform(withKeyModifiers: .command) {
                Thread.sleep(forTimeInterval: 3)
                self.shot("command-held-" + name)
            }
            Thread.sleep(forTimeInterval: 1)
            // The menu bar, from the top edge
            let board = Self.board.coordinate(withNormalizedOffset: .zero)
            board.withOffset(CGVector(dx: full / 2, dy: 2)).press(
                forDuration: 0.05, thenDragTo: board.withOffset(CGVector(dx: full / 2, dy: 120)))
            shot("menu-bar-" + name)
            let menu = app.menuBars.firstMatch
            print("walk: menu bar", menu.exists, menu.exists ? menu.menuBarItems.allElementsBoundByIndex.map(\.label) : [])
            let game = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Game'")).allElementsBoundByIndex
            print("walk: game menus", game.map { "\($0.elementType.rawValue) \($0.frame)" })
            if let top = game.first(where: { $0.frame.minY < 40 && $0.isHittable }) {
                top.tap()
                shot("menu-bar-game-" + name)
            }
        }
    }

    // MARK: A file dragged in

    @MainActor
    func testAFileDraggedIn() throws {
        let app = try start(["-uiTestScreen", "gameScriptWindows"], sideways: true)
        XCTAssertTrue(app.buttons["say hello"].waitForExistence(timeout: 30))
        resize(app, to: 700, 760)
        shot("window")
        let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
        files.launch()
        Thread.sleep(forTimeInterval: 4)
        shot("files")
        print("walk: files", files.frame, files.cells.allElementsBoundByIndex.prefix(20).map { "\($0.label) \($0.frame)" })
        files.terminate()
    }
}
