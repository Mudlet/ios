import XCTest

/// Probe, not to merge: the app as a player goes about it on an iPad, photographed
final class IPadTourUITests: UITestCase {
    @MainActor static let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var n = 0

    @MainActor
    private func start(_ arguments: [String] = [], sideways: Bool = false) throws -> XCUIApplication {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        continueAfterFailure = true
        XCUIDevice.shared.orientation = sideways ? .landscapeLeft : .portrait
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        return launch(arguments)
    }

    @MainActor
    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.2)
        n += 1
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = String(format: "tour-%@-%02d-%@", String(self.name.split(separator: " ").last!.dropLast()), n, name)
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The window's lower right corner dragged so that it is about this large
    @MainActor
    private func resize(_ app: XCUIApplication, to width: CGFloat, _ height: CGFloat? = nil) {
        let frame = app.windows.firstMatch.frame
        let screen = Self.board.coordinate(withNormalizedOffset: .zero)
        // The app's frame is in the screen's points
        let origin = app.frame.origin
        print("tour: window \(frame) app \(app.frame)")
        let corner = CGVector(dx: origin.x + app.frame.width - 6, dy: origin.y + app.frame.height - 6)
        let to = CGVector(dx: origin.x + width - 6, dy: origin.y + (height ?? app.frame.height) - 6)
        screen.withOffset(corner).press(
            forDuration: 0.3, thenDragTo: screen.withOffset(to), withVelocity: .slow, thenHoldForDuration: 0.4)
        Thread.sleep(forTimeInterval: 2)
        print("tour: asked \(width), now window \(app.windows.firstMatch.frame) app \(app.frame)")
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

    @MainActor
    private func startScreen(sideways: Bool) throws {
        let app = try start(sideways: sideways)
        shot("newcomer")
        tap(button(app, "About Abandoned Realms"), "about-game")
        shot("listed-game")
        tap(app.buttons["Close"], "close")
        play(app)
        backToList(app)
        shot("with-a-game-open")
        tap(button(app, "Edit"), "edit")
        shot("editor")
        app.swipeUp()
        shot("editor-lower")
        tap(app.buttons["Cancel"], "cancel")
        tap(app.buttons["Settings"], "settings")
        shot("settings")
        tap(app.buttons["Close"], "close")
        tap(app.buttons["Help and about"], "help")
        shot("about")
    }

    @MainActor func testStartUpright() throws { try startScreen(sideways: false) }
    @MainActor func testStartSideways() throws { try startScreen(sideways: true) }

    @MainActor
    private func game(sideways: Bool) throws {
        let app = try start(sideways: sideways)
        play(app)
        shot("connected")
        send(app, "Ann")
        send(app, "secret")
        shot("logged-in-typing")
        send(app, "look")
        shot("after-look")
        tap(app.buttons["Game"], "game-menu")
        shot("game-menu")
        tap(app.buttons["Game options"], "options")
        shot("options")
        tap(app.buttons["Done"].exists ? app.buttons["Done"] : app.buttons["Close"], "close-options")
        tap(app.buttons["History"], "history")
        shot("history")
        app.pressKey(.escape)
        tap(app.buttons["Game"], "game-menu")
        tap(button(app, "Packages of"), "packages")
        shot("packages")
        tap(button(app, "Explore"), "explore")
        shot("packages-explore")
    }

    @MainActor func testGameUpright() throws { try game(sideways: false) }
    @MainActor func testGameSideways() throws { try game(sideways: true) }

    @MainActor
    func testMap() throws {
        let app = try start(["-uiTestScreen", "mapCorner"])
        shot("corner-upright")
        tap(app.buttons["Map"].firstMatch.exists ? app.buttons["Map"].firstMatch : app.switches["Map"].firstMatch, "map")
        shot("in-front-upright")
        XCUIDevice.shared.orientation = .landscapeLeft
        shot("turned")
        let line = self.line(app)
        line.tap()
        shot("sideways-keyboard")
        line.typeText("look\n")
        shot("sideways-keyboard-sent")
        XCUIDevice.shared.orientation = .portrait
        shot("turned-back")
    }

    /// A window made half as wide, then a phone's width, and full again, with a game in it
    @MainActor
    func testResizeAGame() throws {
        let app = try start(sideways: true)
        play(app)
        send(app, "Ann")
        send(app, "secret")
        line(app).tap()
        line(app).typeText("unsent words")
        shot("full")
        for (width, name) in [(CGFloat(860), "wide"), (590, "half"), (390, "narrow")] {
            resize(app, to: width)
            shot(name)
        }
        backToList(app)
        shot("narrow-list")
        resize(app, to: 590)
        shot("half-list")
        resize(app, to: 1100)
        shot("full-again")
    }

    @MainActor
    func testResizeTheMap() throws {
        let app = try start(["-uiTestScreen", "mapCorner"], sideways: true)
        shot("full")
        for (width, name) in [(CGFloat(860), "wide"), (700, "seven"), (590, "half"), (390, "narrow")] {
            resize(app, to: width)
            shot(name)
        }
        resize(app, to: 1100)
        shot("full-again")
    }

    @MainActor
    func testResizeSettings() throws {
        let app = try start(["-uiTestScreen", "settingsHub"], sideways: true)
        shot("full")
        tap(button(app, "Map"), "map-page")
        shot("map-page")
        for (width, name) in [(CGFloat(860), "wide"), (590, "half"), (390, "narrow")] {
            resize(app, to: width)
            shot(name)
        }
        resize(app, to: 1100)
        shot("full-again")
    }

    @MainActor
    func testResizeTheEditor() throws {
        let app = try start(sideways: true)
        addAGame(app)
        let name = app.textFields.firstMatch
        if name.waitForExistence(timeout: 5) {
            name.tap()
            name.typeText("Half typed")
        }
        shot("typing")
        for (width, name) in [(CGFloat(590), "half"), (390, "narrow"), (1100, "full-again")] {
            resize(app, to: width)
            shot(name)
        }
    }

    @MainActor
    func testScripts() throws {
        let app = try start(["-uiTestScreen", "scripts"])
        shot("upright")
        XCUIDevice.shared.orientation = .landscapeLeft
        shot("sideways")
        tap(button(app, "Triggers"), "triggers")
        tap(button(app, "Combat"), "combat")
        tap(button(app, "You hit"), "item")
        shot("item")
        let lua = app.textViews.firstMatch
        if lua.waitForExistence(timeout: 5) {
            lua.tap()
            shot("lua-keyboard")
        }
        for (width, name) in [(CGFloat(860), "wide"), (590, "half"), (390, "narrow"), (1100, "full-again")] {
            resize(app, to: width)
            shot(name)
        }
    }

    @MainActor
    func testPackages() throws {
        let app = try start(["-uiTestScreen", "packages"], sideways: true)
        shot("installed")
        let row = app.collectionViews.cells.element(boundBy: 1)
        if row.waitForExistence(timeout: 5) {
            row.tap()
            shot("detail")
        }
    }

    @MainActor
    func testTwoGames() throws {
        let app = try start(sideways: true)
        play(app)
        backToList(app)
        app.tapUncovered(listedGame(app, "Achaea"))
        shot("second")
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS ', game '")).firstMatch, "title")
        shot("switcher")
        app.pressKey(.escape)
        backToList(app)
        shot("list-over-game")
        resize(app, to: 590)
        shot("list-half")
    }

    @MainActor
    func testScriptWindows() throws {
        let app = try start(["-uiTestScreen", "gameScriptWindows"], sideways: true)
        shot("sideways")
        XCUIDevice.shared.orientation = .portrait
        shot("upright")
        line(app).tap()
        shot("upright-keyboard")
        resize(app, to: 390)
        shot("narrow")
    }

    @MainActor
    func testPointerAndKeys() throws {
        let app = try start(sideways: true)
        play(app)
        send(app, "Ann")
        send(app, "secret")
        app.buttons["Game"].hover()
        shot("hover")
        app.staticTexts["Welcome to Fake MUD!"].firstMatch.rightClick()
        shot("right-click")
        app.pressKey(.escape)
        app.pressKey("f", modifierFlags: .command)
        shot("search")
        app.pressKey(.escape)
        app.pressKey(",", modifierFlags: .command)
        shot("command-comma")
    }
}
