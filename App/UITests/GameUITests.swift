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
        // A setting found reads where it is first: "Abandoned Realms › Connection, GMCP"
        let gmcp = app.switches.matching(NSPredicate(format: "label ENDSWITH ', GMCP'")).firstMatch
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

    // PROBE, never merged: the burst typed as soon as the password is sent, as in the tests that failed
    @MainActor
    private func probeFollow(_ variant: Int) {
        var counts: [String: Int] = [:]
        let start = Date.now
        var turn = 0
        while Date.now.timeIntervalSince(start) < 760 {
            turn += 1
            let app = openGame(["-followVariant", "\(variant)"])
            send(app, "Ann")
            send(app, "secret")
            send(app, "burst")
            sleep(4)
            let newest = app.staticTexts["Do you want to continue? (y/n)"]
            let input = app.textFields["Command"]
            var state = newest.exists && newest.frame.maxY <= input.frame.minY + 1 ? "good" : "SHORT"
            if state != "good" {
                sleep(8)
                state = newest.exists && newest.frame.maxY <= input.frame.minY + 1 ? "LATE" : "STUCK"
                screenshot(app, named: "\(state)-v\(variant)-\(turn)")
            }
            counts[state, default: 0] += 1
            print("PROBE v\(variant) turn \(turn) \(state)")
            app.terminate()
        }
        print("PROBE v\(variant) total \(counts.sorted { $0.key < $1.key })")
        XCTFail("the probe's logs are kept only from a failed run")
    }

    @MainActor func testFollowProbe0() { probeFollow(0) }
    @MainActor func testFollowProbe100() { probeFollow(100) }

    // While typing, the keyboard up: a burst of lines a phone wraps ends on screen, above the input line, with no jump
    // to the newest offered
    @MainActor
    func testABurstWithTheKeyboardUpEndsOnScreen() throws {
        let app = openGame()
        send(app, "Ann")
        // Else "secret" can go to the command line in the moment before the password's field takes its place
        XCTAssertTrue(app.secureTextFields["Password"].waitForExistence(timeout: 10))
        send(app, "secret")
        let line = app.textFields["Command"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        send(app, "burst")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard is up")
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        let last = app.staticTexts["Do you want to continue? (y/n)"]
        let jump = app.buttons.matching(
            NSPredicate(
                format: "label == 'Jump to newest' OR label ENDSWITH ' new line' OR label ENDSWITH ' new lines'")
        ).firstMatch
        let shown = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                last.exists && console.frame.contains(last.frame) && last.frame.maxY <= line.frame.minY
            }, object: nil)
        let result = XCTWaiter().wait(for: [shown], timeout: 10)
        screenshot(app, named: "game-screen-burst-keyboard-up")
        XCTAssertEqual(
            result, .completed,
            "the burst's last line is on screen: exists \(last.exists), at \(last.exists ? last.frame : .null), console \(console.frame)"
        )
        XCTAssertFalse(jump.exists, "the console still follows the newest line")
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

    /// A flick down the console from its middle, as a player's thumb: the game's own windows sit over its top
    /// (the fake game's chat), and take a drag that starts on them, all the more with the keyboard up and the console
    /// short
    @MainActor
    private func scrollBack(_ app: XCUIApplication) {
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        console.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.05, thenDragTo: console.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.0)),
            withVelocity: .fast, thenHoldForDuration: 0)
    }

    @MainActor
    func testScrolledBackNewLinesAreCountedAndJumpedTo() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        for _ in 0..<8 { send(app, "look") }
        scrollBack(app)
        send(app, "look")
        let jump = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'new lines'")).firstMatch
        XCTAssertTrue(jump.waitForExistence(timeout: 10))
        screenshot(app, named: "game-screen-scrolled-back")
        jump.tap()
        XCTAssertTrue(jump.waitForNonExistence(timeout: 2))
    }

    // The field would take ⌘↓ as the end of its text, before the button's shortcut saw it
    @MainActor
    func testCommandDownJumpsToTheNewestFromTheInputLine() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        for _ in 0..<8 { send(app, "look") }
        scrollBack(app)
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
        // The console's line itself, as wide as the console: SwiftUI gives a text with links a second element of the same
        // label beside it, as wide as the text
        let exits = app.staticTexts.matching(identifier: "consoleLine")
            .matching(NSPredicate(format: "label == 'Exits: north, south'")).firstMatch
        XCTAssertTrue(exits.waitForExistence(timeout: 10))
        screenshot(app, named: "game-screen-links")
        app.links["north"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["north"].waitForExistence(timeout: 10))

        // Off the links, whose own long press is the system's
        exits.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 20, dy: 0))
            .press(forDuration: 1)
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
