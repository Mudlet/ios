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
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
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

    // A new install's first game shows the tour, which the start screen does not, and Help and about takes it again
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

    // The tour is of the game screen, which from the start screen is not the one under Help and about on an iPhone
    @MainActor
    func testTheTourFromTheStartScreensHelpGoesToTheGame() throws {
        let app = XCUIApplication()
        app.launchArguments += Self.fakeEngine + Self.noNotificationsExplanation + Self.reset
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        let welcome = app.staticTexts["Welcome to Mudlet!"]
        takeTheTourFromTheStartScreen(app)
        let waits = app.staticTexts["The tour starts when you open a game."]
        XCTAssertTrue(waits.waitForExistence(timeout: 10))
        // It lies over the game's row
        app.buttons["Close"].tap()
        XCTAssertTrue(waits.waitForNonExistence(timeout: 5))
        tapGame(app)
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        app.buttons["Skip tour"].tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))

        backToList(app)
        takeTheTourFromTheStartScreen(app)
        XCTAssertTrue(welcome.waitForExistence(timeout: 10), "over the open game")
        screenshot(app, named: "tour-from-start")
        app.buttons["Skip tour"].tap()
        XCTAssertTrue(app.textFields["Command"].wait(for: \.isHittable, toEqual: true, timeout: 10))
    }

    @MainActor
    private func takeTheTourFromTheStartScreen(_ app: XCUIApplication) {
        app.startBar.buttons["Help and about"].tap()
        let tour = app.buttons["Take a UI tour"]
        XCTAssertTrue(app.navigationBars["Help and about"].waitForExistence(timeout: 10))
        scrollTo(tour, in: app)
        tour.tap()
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

    // Android's settings hub: a section for each open game, then New games, then the app
    @MainActor
    func testTheListsSettingsHaveTheOpenGamesPagesToo() throws {
        let app = openGame()
        backToList(app)
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 10))
        // The page New games has not, as Mudlet keeps its settings for every game; the game's own name is in the list
        // behind too
        let sound = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sound'")).firstMatch
        XCTAssertTrue(sound.waitForExistence(timeout: 5), "the open game's section, first")
        sound.tap()
        XCTAssertTrue(app.navigationBars["Sound"].waitForExistence(timeout: 10))
    }

    // Desktop's main window keys, in the app's Game menu
    @MainActor
    func testCommandPOpensTheSettingsAndOptionCommandCTheOpenGames() throws {
        let app = openGame()
        app.pressKey("p", modifierFlags: .command)
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10), "the settings")
        XCTAssertTrue(app.staticTexts["Abandoned Realms"].waitForExistence(timeout: 5), "the game's among them")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        app.pressKey("c", modifierFlags: [.command, .option])
        XCTAssertTrue(app.navigationBars["Open games"].waitForExistence(timeout: 10))
    }

    // A setting Mudlet reads as the game connects, changed while it is connected, waits for the next connection
    @MainActor
    func testAGamesSettingChangedWhileConnectedSaysItWaitsForTheNextConnection() throws {
        let app = openGame()
        app.navigationBars.buttons["Game"].tap()
        tapOnceStill(app.buttons["gameMenuSettings"])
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

    // A game's setting is found for the game and for the games to come
    @MainActor
    func testTheSettingsSearchLooksInOneGameAlone() throws {
        let app = launch(["-uiTestScreen", "settingsHub"])
        let search = app.searchFields["Search settings"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.tap()
        search.typeText("GMCP")
        let found = app.switches.matching(NSPredicate(format: "label ENDSWITH ', GMCP'"))
        XCTAssertTrue(found.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(found.count, 2)
        let place = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Search in'")).firstMatch
        XCTAssertTrue(place.exists)
        place.tap()
        tapOnceStill(app.buttons["Fake"].firstMatch)
        let one = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: found)
        XCTAssertEqual(XCTWaiter().wait(for: [one], timeout: 5), .completed)
        XCTAssertTrue(found.firstMatch.label.hasPrefix("Fake"), found.firstMatch.label)
        screenshot(app, named: "settings-search-in-game")
        try audit(app)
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

    // A script's map on a page of the dock has that search too, on any device
    @MainActor
    func testCommandFSearchesTheTextWithAScriptsMapOverIt() throws {
        let app = launch(["-uiTestScreen", "dockedMapper"])
        let page = app.buttons["mapper"]
        XCTAssertTrue(page.waitForExistence(timeout: 30))
        page.tap()
        let rooms = app.textFields["Find a room"]
        XCTAssertTrue(rooms.waitForExistence(timeout: 10))
        app.pressKey("f", modifierFlags: .command)
        XCTAssertTrue(app.textFields["Search the game's text"].waitForExistence(timeout: 5))
        app.pressKey("f", modifierFlags: [.command, .option])
        app.typeText("hall")
        waitForText("hall", in: rooms)
        screenshot(app, named: "command-f-docked-mapper")
    }

    // An iPad turned upright moves the map from beside the text to over it, which is not the player opening the map
    @MainActor
    func testTurningAnIPadWithTheMapShownLeavesTheLineTheKeyboard() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's map beside the text")
        let app = openGame()
        app.navigationBars.buttons["Map"].tap()
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        // The text is out of VoiceOver's reach only while the map is over it
        let text = app.staticTexts["Welcome to Fake MUD!"]
        XCTAssertTrue(text.waitForExistence(timeout: 10), "the map is beside the text")
        let line = app.textFields["Command"]
        line.tap()
        line.typeText("half")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(text.waitForNonExistence(timeout: 10), "the map is over the text")
        // Longer than the map takes to ask for the focus
        Thread.sleep(forTimeInterval: 1)
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: line)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the line has the keyboard")
        screenshot(app, named: "ipad-turned-while-typing")
        line.typeText(" typed")
        waitForText("half typed", in: line)
    }

    // The map beside the text has a search of its own, which is not to take the key from the text's
    @MainActor
    func testCommandFSearchesTheTextWithTheMapBesideIt() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's map beside the text")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = openGame()
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 10))
        app.pressKey("f", modifierFlags: .command)
        XCTAssertTrue(app.textFields["Search the game's text"].waitForExistence(timeout: 5))
        app.pressKey("f", modifierFlags: [.command, .option])
        app.typeText("hall")
        waitForText("hall", in: app.textFields["Find a room"])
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

        app.buttons["Reconnect to Abandoned Realms"].firstMatch.tap()
        XCTAssertTrue(banner.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Welcome to Fake MUD!").count, 2)
    }

    @MainActor
    func testThePlayersDisconnectShowsNoBanner() throws {
        let app = openGame()
        app.buttons["Game"].tap()
        app.buttons["Disconnect from Abandoned Realms"].tap()
        XCTAssertTrue(title(app, saying: "Disconnected").waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Connection to Abandoned Realms lost."].exists)
        // In its place, the way back
        let connect = app.buttons["Connect to Abandoned Realms"]
        XCTAssertTrue(connect.waitForExistence(timeout: 5))
        screenshot(app, named: "game-screen-not-connected")
        try audit(app)
        connect.tap()
        XCTAssertTrue(title(app, saying: "Connected").waitForExistence(timeout: 10))
        XCTAssertTrue(connect.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testConnectAtTheLargestTextSizeAndRightToLeft() throws {
        for (name, arguments) in [("largest-text", Self.largestText), ("right-to-left", Self.rightToLeft)] {
            let app = openGame(arguments)
            app.pressKey("d", modifierFlags: .command)
            XCTAssertTrue(app.buttons["Connect to Abandoned Realms"].waitForExistence(timeout: 10))
            screenshot(app, named: "game-screen-not-connected-" + name)
            try audit(app)
        }
    }

    @MainActor
    func testCommandDAndCommandRDisconnectAndReconnectWithTheMenuClosed() throws {
        let app = openGame()
        app.pressKey("d", modifierFlags: .command)
        XCTAssertTrue(title(app, saying: "Disconnected").waitForExistence(timeout: 10))
        app.pressKey("r", modifierFlags: .command)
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
        app.pressKey("d", modifierFlags: .command)
        app.pressHelpKey()
        // Not Escape: the history opens searching, and Escape ends the search
        app.buttons["Close the history"].firstMatch.tap()
        XCTAssertTrue(history.waitForNonExistence(timeout: 10))
        let about = app.navigationBars["Help and about"]
        XCTAssertFalse(about.waitForExistence(timeout: 2), "the ask over the history shown late")
        XCTAssertFalse(title(app, saying: "Disconnected").exists, "Command-D acted on the game behind the history")
        app.pressHelpKey()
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
                    // Asking for the two frames took CI's iPad six seconds once
                    XCTWaiter().wait(for: [shown], timeout: 30), .completed,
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

    /// Looks until the text is more than the console holds, with room to scroll back in: an iPad's is twice as high once
    /// the keyboard is down
    @MainActor
    private func fillScreen(_ app: XCUIApplication) {
        for _ in 0..<(UIDevice.current.userInterfaceIdiom == .pad ? 16 : 8) { send(app, "look") }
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
        fillScreen(app)
        scrollBack(app)
        send(app, "look")
        let jump = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'new lines'")).firstMatch
        XCTAssertTrue(jump.waitForExistence(timeout: 10))
        screenshot(app, named: "game-screen-scrolled-back")
        jump.tap()
        XCTAssertTrue(jump.waitForNonExistence(timeout: 2))
    }

    /// Return leaves the keyboard up: were it to go down and come back, the console would grow to the newest line and
    /// follow it from there
    @MainActor
    func testALineSentAFewLinesBackLeavesTheConsoleThere() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        fillScreen(app)
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        let middle = console.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // Held at its end, so that it goes no further: less than the keyboard's height
        middle.press(
            forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: 80)), withVelocity: .slow,
            thenHoldForDuration: 0.5)
        XCTAssertTrue(app.buttons["Jump to newest"].waitForExistence(timeout: 5), "the console was scrolled back")
        send(app, "look")
        let jump = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'new lines'")).firstMatch
        XCTAssertTrue(jump.waitForExistence(timeout: 10), "the console left its place as the line was sent")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the keyboard went down with the line sent")
        screenshot(app, named: "game-screen-sent-scrolled-back")
    }

    // The field would take ⌘↓ as the end of its text, before the button's shortcut saw it
    @MainActor
    func testCommandDownJumpsToTheNewestFromTheInputLine() throws {
        let app = openGame()
        send(app, "Ann")
        send(app, "secret")
        fillScreen(app)
        scrollBack(app)
        send(app, "look")
        let jump = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'new lines'")).firstMatch
        XCTAssertTrue(jump.waitForExistence(timeout: 10))
        let line = app.textFields["Command"]
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: line)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the line has the focus")
        app.pressKey(.downArrow, modifierFlags: .command)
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
