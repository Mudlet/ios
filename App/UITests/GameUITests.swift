import XCTest

final class GameUITests: UITestCase {
    @MainActor
    private func openGame(_ arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments)
        tapGame(app)
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func tapGame(_ app: XCUIApplication) {
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        scrollTo(game, in: app)
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.tap()
    }

    /// The title's element, whatever its type: its name and state are read as one
    @MainActor
    private func title(_ app: XCUIApplication, saying state: String) -> XCUIElement {
        app.navigationBars["Abandoned Realms"].descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", state)).firstMatch
    }

    @MainActor
    private func send(_ app: XCUIApplication, _ line: String) {
        let input = app.textFields["Command"].exists ? app.textFields["Command"] : app.secureTextFields["Password"]
        input.tap()
        input.typeText(line + "\n")
    }

    // A new install's first game shows the tour, which the profile list does not, and Help and about takes it again
    @MainActor
    func testTheFirstGameShowsTheTourAndHelpTakesItAgain() throws {
        let app = XCUIApplication()
        app.launchArguments += Self.fakeEngine + Self.noNotificationsExplanation + Self.reset
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        let welcome = app.staticTexts["Welcome to Mudlet!"]
        XCTAssertFalse(welcome.waitForExistence(timeout: 5), "no game screen yet")
        tapGame(app)
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        app.buttons["Skip tour"].tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))

        app.navigationBars.buttons["Game"].tap()
        app.buttons["gameMenuAbout"].tap()
        let again = app.buttons["Take a UI tour"]
        scrollTo(again, in: app)
        again.tap()
        XCTAssertTrue(app.buttons["Done"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
    }

    @MainActor
    func testTheGamesTextAndAnswers() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        send(app, "look")
        XCTAssertTrue(app.staticTexts["The Square"].waitForExistence(timeout: 10))
        XCTAssertTrue(title(app, saying: "Connected").exists)
        screenshot(app, named: "game-screen")
        try audit(app)
    }

    @MainActor
    func testOnAPhoneTheMapButtonAndTheMenuBringTheMapInFrontAndPutItAway() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "a phone's map in front")
        let app = openGame()
        let map = app.navigationBars.buttons["Map"]
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        let search = app.textFields["Find a room"]
        XCTAssertFalse(search.exists)
        XCTAssertFalse(map.isSelected)
        map.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(map.isSelected)
        screenshot(app, named: "game-map")
        try audit(app)
        map.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        // The game menu's item, where a hardware keyboard's menu and VoiceOver reach it too
        app.navigationBars.buttons["Game"].tap()
        app.buttons["gameMenuMap"].tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
    }

    @MainActor
    func testTheGameMenuOpensTheGamesSettingsAndTheApps() throws {
        let app = openGame()
        app.navigationBars.buttons["Game"].tap()
        let settings = app.buttons["gameMenuSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Abandoned Realms"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["New games"].exists, "opened from a game: its settings and the app's")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].exists)
    }

    // Desktop's main window keys, in the app's Game menu
    @MainActor
    func testCommandPOpensTheSettingsAndOptionCommandCTheOpenGames() throws {
        let app = openGame()
        app.typeKey("p", modifierFlags: .command)
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10), "the settings")
        XCTAssertTrue(app.staticTexts["Abandoned Realms"].waitForExistence(timeout: 5), "the game's among them")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        app.typeKey("c", modifierFlags: [.command, .option])
        XCTAssertTrue(app.navigationBars["Open games"].waitForExistence(timeout: 10))
    }

    // A setting Mudlet reads as the game connects, changed while it is connected, waits for the next connection
    @MainActor
    func testAGamesSettingChangedWhileConnectedSaysItWaitsForTheNextConnection() throws {
        let app = openGame()
        app.navigationBars.buttons["Game"].tap()
        app.buttons["gameMenuSettings"].tap()
        let search = app.searchFields["Search settings"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("GMCP")
        let gmcp = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'GMCP'")).firstMatch
        XCTAssertTrue(gmcp.waitForExistence(timeout: 5))
        gmcp.switches.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["This takes effect the next time you connect."].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTheGameMenuOpensTheGamesPackages() throws {
        let app = openGame()
        app.navigationBars.buttons["Game"].tap()
        let open = app.buttons["Packages of Abandoned Realms"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        let packages = app.navigationBars["Packages"]
        XCTAssertTrue(packages.waitForExistence(timeout: 10))
        XCTAssertTrue(packages.staticTexts["Abandoned Realms"].exists, "the game's name under the title")
        XCTAssertTrue(app.staticTexts["No packages installed"].waitForExistence(timeout: 10), "the engine's list")
        screenshot(app, named: "game-packages")
        try audit(app)
        packages.buttons["Done"].tap()
        XCTAssertTrue(packages.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].exists)
    }

    @MainActor
    func testOnAnIPadInLandscapeTheMapIsBesideTheTextAndTheButtonPutsItAway() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's map beside the text")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = openGame()
        let search = app.textFields["Find a room"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].isHittable)
        screenshot(app, named: "ipad-game-map-beside")
        try audit(app)
        let map = app.navigationBars.buttons["Map"]
        XCTAssertTrue(map.isSelected)
        map.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testADropShowsTheBannerAndReconnectTakesItAway() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        send(app, "quit")
        let banner = app.staticTexts["Connection to Abandoned Realms lost."]
        XCTAssertTrue(banner.waitForExistence(timeout: 10))
        screenshot(app, named: "game-screen-dropped")
        try audit(app)

        app.buttons["Reconnect"].firstMatch.tap()
        XCTAssertFalse(banner.waitForExistence(timeout: 2))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Welcome to Fake MUD!").count, 2)
    }

    @MainActor
    func testThePlayersDisconnectShowsNoBanner() throws {
        let app = openGame()
        app.buttons["Game"].tap()
        app.buttons["Disconnect"].tap()
        XCTAssertTrue(title(app, saying: "Disconnected").waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Connection to Abandoned Realms lost."].exists)
    }

    @MainActor
    func testCommandDAndCommandRDisconnectAndReconnectWithTheMenuClosed() throws {
        let app = openGame()
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(title(app, saying: "Disconnected").waitForExistence(timeout: 10))
        app.typeKey("r", modifierFlags: .command)
        XCTAssertTrue(title(app, saying: "Connected").waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Welcome to Fake MUD!").count, 2)
    }

    @MainActor
    func testKeysPressedOverTheHistoryDoNothingAndAboutOpensAfter() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        send(app, "look")
        app.buttons["History"].tap()
        // By its title, as the game screen's command bar has a "look" button of its own
        let history = app.navigationBars["Command history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        app.typeKey("d", modifierFlags: .command)
        app.typeKey("?", modifierFlags: .command)
        // Not Escape: the history opens searching, and Escape ends the search
        app.buttons["Close the history"].firstMatch.tap()
        XCTAssertTrue(history.waitForNonExistence(timeout: 10))
        let about = app.navigationBars["Help and about"]
        XCTAssertFalse(about.waitForExistence(timeout: 2), "the ask over the history shown late")
        XCTAssertFalse(title(app, saying: "Disconnected").exists, "Command-D acted on the game behind the history")
        app.typeKey("?", modifierFlags: .command)
        XCTAssertTrue(about.waitForExistence(timeout: 10), "the ask the history swallowed left About's flag set")
    }

    // Aardwolf's welcome art, lines a phone wraps, then its answer to a new character's "y": each a batch of more
    // than a screen, at the default text size and the largest
    @MainActor
    func testABurstOfLinesAtTheBottomIsFollowedToItsEnd() throws {
        for arguments in [[], Self.largestText] {
            let app = openGame(arguments)
            send(app, "Ann")
            send(app, "secret")
            let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
            // Any of the jump's labels: with a count of new lines or none
            let jump = app.buttons.matching(
                NSPredicate(
                    format: "label == 'Jump to newest' OR label ENDSWITH ' new line' OR label ENDSWITH ' new lines'")
            ).firstMatch
            for (command, last) in [
                ("burst", "Do you want to continue? (y/n)"),
                ("newchar", "Please choose a password for Mugamibu or 'Q' to quit: "),
            ] {
                send(app, command)
                let newest = app.staticTexts[last]
                XCTAssertTrue(newest.waitForExistence(timeout: 10), "\(command) came")
                let shown = XCTNSPredicateExpectation(
                    predicate: NSPredicate { _, _ in console.frame.contains(newest.frame) }, object: nil)
                XCTAssertEqual(
                    XCTWaiter().wait(for: [shown], timeout: 5), .completed,
                    "the end of \(command) is in view, \(arguments)")
                XCTAssertFalse(jump.exists, "the console still follows the newest line after \(command), \(arguments)")
                screenshot(app, named: "game-screen-\(command)\(arguments.isEmpty ? "" : "-largest-text")")
            }
            app.terminate()
        }
    }

    @MainActor
    func testSendsWithTheKeyboardUpKeepTheNewestLineInView() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        let jump = app.buttons.matching(
            NSPredicate(
                format: "label == 'Jump to newest' OR label ENDSWITH ' new line' OR label ENDSWITH ' new lines'")
        ).firstMatch
        // Replies of four lines and of one, more than a screen in all, each sent with the keyboard up
        for (turn, command) in Array(repeating: ["look", "say hello"], count: 5).joined().enumerated() {
            send(app, command)
            let reply = app.staticTexts[command == "look" ? "Exits: north, south" : "You say, \"hello\""]
            XCTAssertTrue(reply.waitForExistence(timeout: 10))
            sleep(1)
            XCTAssertFalse(jump.exists, "the console stopped following after send \(turn + 1), \(command)")
            let newest = app.staticTexts.matching(identifier: "consoleLine").allElementsBoundByIndex.last
            XCTAssertTrue(
                newest.map { console.frame.contains($0.frame) } == true, "the newest line is in view after \(command)")
        }
        screenshot(app, named: "game-screen-sends-followed")
    }

    // A player reads back while typing: the keyboard up, after a screen of text that wraps
    @MainActor
    func testASwipeWithTheKeyboardUpScrollsBack() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        send(app, "burst")
        let last = app.staticTexts["Do you want to continue? (y/n)"]
        XCTAssertTrue(last.waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the keyboard is up")
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        let jump = app.buttons.matching(
            NSPredicate(
                format: "label == 'Jump to newest' OR label ENDSWITH ' new line' OR label ENDSWITH ' new lines'")
        ).firstMatch
        sleep(1)
        let before = app.staticTexts["consoleTrace"].label
        let mark = XCTAttachment(string: before.replacingOccurrences(of: " | ", with: "\n"))
        mark.name = "trace-before-swipe"
        mark.lifetime = .keepAlways
        add(mark)
        console.swipeDown()
        // What became of the swipe, as the jump alone cannot tell a scroll that never came from one taken back
        var seen: [String] = []
        for wait in [0, 1, 3] {
            if wait > 0 { sleep(UInt32(wait)) }
            seen.append("after \(wait) s: newest in view \(console.frame.intersects(last.frame)), jump \(jump.exists)")
        }
        seen.append("trace: " + app.staticTexts["consoleTrace"].label.replacingOccurrences(of: " | ", with: "\n"))
        let note = XCTAttachment(string: seen.joined(separator: "\n"))
        note.name = "swipe-keyboard-up"
        note.lifetime = .keepAlways
        add(note)
        screenshot(app, named: "game-screen-swiped-back-keyboard-up")
        func traced(_ name: String, _ gesture: () -> Void) {
            let before = app.staticTexts["consoleTrace"].label.components(separatedBy: " | ").count
            gesture()
            sleep(2)
            let after = app.staticTexts["consoleTrace"].label.components(separatedBy: " | ")
            let note = XCTAttachment(
                string:
                    "\(name): events \(before) -> \(after.count), jump \(jump.exists), keyboard \(app.keyboards.firstMatch.exists)\n"
                    + after.suffix(12).joined(separator: "\n"))
            note.name = "trace-" + name
            note.lifetime = .keepAlways
            add(note)
            if jump.exists {
                jump.tap()
                sleep(1)
            }
        }
        traced("up-app-swipe") { app.swipeDown() }
        traced("up-long-drag") {
            console.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).press(
                forDuration: 0.05, thenDragTo: console.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        }
        app.buttons["Hide the keyboard"].tap()
        sleep(1)
        traced("down-swipe") { console.swipeDown() }
        XCTAssertTrue(jump.exists, "a swipe down with the keyboard up scrolled back: \(seen.joined(separator: "; "))")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the keyboard stays up")
    }

    @MainActor
    func testScrolledBackNewLinesAreCountedAndJumpedTo() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        for _ in 0..<8 { send(app, "look") }
        app.scrollViews.firstMatch.swipeDown()
        app.scrollViews.firstMatch.swipeDown()
        send(app, "look")
        let jump = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'new lines'")).firstMatch
        XCTAssertTrue(jump.waitForExistence(timeout: 10))
        screenshot(app, named: "game-screen-scrolled-back")
        jump.tap()
        XCTAssertFalse(jump.waitForExistence(timeout: 2))
    }

    // The field would take ⌘↓ as the end of its text, before the button's shortcut saw it
    @MainActor
    func testCommandDownJumpsToTheNewestFromTheInputLine() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        for _ in 0..<8 { send(app, "look") }
        app.scrollViews.firstMatch.swipeDown()
        app.scrollViews.firstMatch.swipeDown()
        send(app, "look")
        let jump = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'new lines'")).firstMatch
        XCTAssertTrue(jump.waitForExistence(timeout: 10))
        let line = app.textFields["Command"]
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: line)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the line has the focus")
        line.typeKey(.downArrow, modifierFlags: .command)
        XCTAssertFalse(jump.waitForExistence(timeout: 2))
    }

    @MainActor
    func testALinkIsFollowedByATapAndPickedFromItsMenuByALongPress() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        send(app, "look")
        let exits = app.staticTexts["Exits: north, south"]
        XCTAssertTrue(exits.waitForExistence(timeout: 10))
        screenshot(app, named: "game-screen-links")
        // "north" is the middle of the line's nineteen characters, in a monospaced font
        exits.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["north"].waitForExistence(timeout: 10))

        // Off the links, whose own long press is the system's
        exits.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).press(forDuration: 1)
        let look = app.buttons["Look around"]
        XCTAssertTrue(look.waitForExistence(timeout: 10))
        screenshot(app, named: "game-screen-link-menu")
        look.tap()
        let squares = app.staticTexts.matching(identifier: "The Square")
        let twice = expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: squares)
        wait(for: [twice], timeout: 10)
    }

    @MainActor
    func testTheGameScreenAtTheLargestTextSizeAndRightToLeft() throws {
        for (name, arguments) in [("largest-text", Self.largestText), ("right-to-left", Self.rightToLeft)] {
            let app = openGame(arguments)
            send(app, "Ann")
            screenshot(app, named: "game-screen-" + name)
            try audit(app)
        }
    }
}
