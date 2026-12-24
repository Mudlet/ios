import XCTest

/// Several games open against the fake engine (Android's `GameSwitcherTest` and `GameSwipeTest`): the title's reading,
/// its swipe, the switcher it shows and the keyboard's switches.
final class GameSwitcherUITests: UITestCase {
    private static let games = ["Abandoned Realms", "Achaea", "3Kingdoms"]

    /// Opens each game of Mudlet's from the start screen in turn, the last in front
    @MainActor
    private func openGames(_ names: [String] = games, _ arguments: [String] = [], callouts: Bool = false)
        -> XCUIApplication
    {
        let app = launch(arguments, callouts: callouts)
        open(names, in: app)
        return app
    }

    @MainActor
    private func open(_ names: [String], in app: XCUIApplication) {
        for (i, name) in names.enumerated() {
            if i > 0 { backToList(app) }
            app.tapUncovered(listedGame(app, name))
            XCTAssertTrue(title(app, name, place: i + 1, of: i + 1).waitForExistence(timeout: 10))
        }
    }

    // Android's FeatureCalloutTest: once two games are open the title's callout says how to switch, and a tap on the
    // title, the switch it points out, dismisses it for good
    @MainActor
    func testTheSecondGameOpenCallsOutTheTitleUntilItIsTapped() throws {
        let app = openGames(Array(Self.games.prefix(1)), callouts: true)
        let callout = app.descendants(matching: .any)["featureCallout"]
        XCTAssertFalse(callout.waitForExistence(timeout: 3), "one game open")
        backToList(app)
        app.tapUncovered(listedGame(app, Self.games[1]))
        XCTAssertTrue(callout.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Switch between your games"].exists)
        screenshot(app, named: "callout-switch-games")
        try audit(app)
        // Not modal: the input line takes taps and keys while it shows, Return among them
        // The fake game asks for a password first, which the line takes as one
        let input = app.textFields["Command"].exists ? app.textFields["Command"] : app.secureTextFields["Password"]
        input.tap()
        input.typeText("look\n")
        XCTAssertTrue(callout.exists)
        // Under the title, not over it: the title takes the tap
        title(app, Self.games[1], place: 2, of: 2).tap()
        XCTAssertTrue(switcher(app).waitForExistence(timeout: 5))
        XCTAssertTrue(callout.waitForNonExistence(timeout: 5))

        relaunchKeepingState(app)
        open(Array(Self.games.prefix(2)), in: app)
        XCTAssertFalse(callout.waitForExistence(timeout: 3), "dismissed by the tap on the title")
    }

    /// The game title as VoiceOver reads it, connected
    @MainActor
    private func title(_ app: XCUIApplication, _ name: String, place: Int, of count: Int) -> XCUIElement {
        app.buttons["\(name), Connected, game \(place) of \(count)"]
    }

    /// The title reads that game, and no other game's title shows
    @MainActor
    private func showing(_ app: XCUIApplication, _ name: String, place: Int, of count: Int = 3) {
        XCTAssertTrue(title(app, name, place: place, of: count).waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS ', game '")).count, 1)
    }

    /// A game's row in the switcher, read as its name and state, then what it has unseen
    @MainActor
    private func row(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        // Not the title, which reads the same and then its place, nor the start screen's row beside the game on an
        // iPad, hence the switcher's list
        switcher(app).buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@ AND NOT label CONTAINS ', game '", "\(name), Connected")
        ).firstMatch
    }

    /// The switcher's own list, apart from the start screen's open games
    @MainActor
    private func switcher(_ app: XCUIApplication) -> XCUIElement {
        app.collectionViews["gameSwitcher"]
    }

    @MainActor
    private func closeFromList(_ app: XCUIApplication, _ name: String) {
        let row = app.buttons["Close \(name)"]
        // The open games are at the list's top, and a list scrolled down has not made their rows
        for _ in 0..<10 where app.uncovered(row) == nil { app.scrolled.swipeDown() }
        row.tap()
        let close = app.buttons["Close game"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(app.buttons["Close \(name)"].waitForNonExistence(timeout: 10))
    }

    @MainActor
    private func swipeTitle(_ app: XCUIApplication, left: Bool) {
        let title = app.buttons.matching(NSPredicate(format: "label CONTAINS ', game '")).firstMatch
        if left { title.swipeLeft() } else { title.swipeRight() }
    }

    @MainActor
    func testASwipeOnTheTitleBringsTheGameBeside_andGoesNoFurtherThanTheEnds() throws {
        let app = openGames()
        // No game after the last
        swipeTitle(app, left: true)
        showing(app, "3Kingdoms", place: 3)
        swipeTitle(app, left: false)
        showing(app, "Achaea", place: 2)
        swipeTitle(app, left: false)
        showing(app, "Abandoned Realms", place: 1)
        // No game before the first
        swipeTitle(app, left: false)
        showing(app, "Abandoned Realms", place: 1)
        swipeTitle(app, left: true)
        showing(app, "Achaea", place: 2)
        // The game swiped to has the console
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].exists)
    }

    @MainActor
    func testRightToLeftASwipeTowardTheStartBringsTheNextGame() throws {
        let app = openGames(Self.games, Self.rightToLeft)
        // The line's start is on the right: a swipe to the left goes back
        swipeTitle(app, left: true)
        showing(app, "Achaea", place: 2)
        swipeTitle(app, left: false)
        showing(app, "3Kingdoms", place: 3)
        swipeTitle(app, left: false)
        showing(app, "3Kingdoms", place: 3)
        screenshot(app, named: "game-title-right-to-left")
    }

    @MainActor
    func testTheTitleAndGamesShowTheSwitcher_whichSwitches_closes_andOpensAnother() throws {
        let app = openGames()
        title(app, "3Kingdoms", place: 3, of: 3).tap()
        let sheet = app.navigationBars["Open games"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        XCTAssertTrue(row(app, "3Kingdoms").isSelected)

        row(app, "Abandoned Realms").tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))
        showing(app, "Abandoned Realms", place: 1)

        app.buttons["Game"].tap()
        app.buttons["Games…"].tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        // Connected, so the switcher asks first
        switcher(app).buttons["Close Achaea"].tap()
        let close = app.buttons["Close game"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(row(app, "Achaea").waitForNonExistence(timeout: 10))

        // The game in front closed: the one to its right takes over, and the switcher stays
        switcher(app).buttons["Close Abandoned Realms"].tap()
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(row(app, "Abandoned Realms").waitForNonExistence(timeout: 10))
        XCTAssertTrue(sheet.exists)
        XCTAssertTrue(row(app, "3Kingdoms").isSelected)

        app.buttons["Open another game"].tap()
        XCTAssertTrue(app.navigationBars["My games"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func probe(_ fix: String, key: Bool) {
        let file = URL(fileURLWithPath: "/tmp/switcher-trace.log")
        for i in 1...2 {
            let app = openGames(["Abandoned Realms", "Achaea"], Self.lastingKeyboard + ["-switcherFix", fix])
            let name = "\(fix) \(key ? "key" : "tap") \(i)"
            try? Data().write(to: file)
            let start = Date().timeIntervalSince1970
            if key {
                app.pressKey("c", modifierFlags: [.command, .option])
            } else {
                title(app, "Achaea", place: 2, of: 2).tap()
            }
            let sheet = app.navigationBars["Open games"]
            print("FOUND \(name): shown \(sheet.waitForExistence(timeout: 8))")
            var pressed: [Double] = []
            for step in 1...4 {
                pressed.append(Date().timeIntervalSince1970 - start)
                app.pressKey(.downArrow)
                let cells = switcher(app).cells.allElementsBoundByIndex.map { "\($0.hasFocus)" }
                print("FOUND \(name): after down \(step) the rows' focus is \(cells)")
            }
            screenshot(app, named: "switcher \(name)")
            pressed.append(Date().timeIntervalSince1970 - start)
            app.pressKey(.return)
            print("FOUND \(name): Return closed it \(sheet.waitForNonExistence(timeout: 4))")
            screenshot(app, named: "after \(name)")
            print("FOUND \(name): keys at \(pressed.map { String(format: "%.1f", $0) })")
            for line in ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n") {
                let parts = line.split(separator: " ", maxSplits: 1)
                guard parts.count == 2, let at = Double(parts[0]) else { continue }
                print("FOUND \(name) TRACE " + String(format: "%.1f ", at - start) + parts[1])
            }
        }
    }

    @MainActor
    func testProbeNoneKey() throws { probe("none", key: true) }

    @MainActor
    func testProbeNoneTap() throws { probe("none", key: false) }

    @MainActor
    func testProbeResignKey() throws { probe("resign", key: true) }

    @MainActor
    func testProbeResignTap() throws { probe("resign", key: false) }

    @MainActor
    func testProbeFocusedKey() throws { probe("focused", key: true) }

    @MainActor
    func testProbeFocusedTap() throws { probe("focused", key: false) }

    @MainActor
    func testProbeBothKey() throws { probe("both", key: true) }

    @MainActor
    func testProbeBothTap() throws { probe("both", key: false) }

    @MainActor
    func testProbeLateKey() throws { probe("late", key: true) }

    @MainActor
    func testProbeLateTap() throws { probe("late", key: false) }

    @MainActor
    func testNoMoreThanFourOpen() throws {
        let app = openGames(Self.games + ["3Scapes"])
        app.buttons.matching(NSPredicate(format: "label CONTAINS ', game '")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Open games"].waitForExistence(timeout: 10))
        let openAnother = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Open another game'")).firstMatch
        scrollTo(openAnother, in: app)
        XCTAssertFalse(openAnother.isEnabled)
    }

    @MainActor
    func testAGameSwitchedBackToHasItsUnsentLineAndItsSearch() throws {
        let app = openGames(Array(Self.games.prefix(2)))
        // Past the fake game's password question, which the line takes as one
        let input = app.textFields["Command"]
        for answer in ["Ann\n", "secret\n"] {
            let field = input.exists ? input : app.secureTextFields["Password"]
            field.tap()
            field.typeText(answer)
        }
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("look under")
        app.buttons["Game"].tap()
        app.buttons["Search the text"].tap()
        let search = app.textFields["Search the game's text"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.typeText("welcome")

        app.pressKey("1", modifierFlags: .command)
        showing(app, "Abandoned Realms", place: 1, of: 2)
        XCTAssertFalse(search.exists, "the other game has no search")
        let other = app.textFields["Command"]
        XCTAssertFalse(other.exists && other.value as? String == "look under", "nor the line")

        app.pressKey("2", modifierFlags: .command)
        showing(app, "Achaea", place: 2, of: 2)
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        XCTAssertEqual(search.value as? String, "welcome")
        XCTAssertEqual(input.value as? String, "look under")
        let taken = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: search)
        taken.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [taken], timeout: 2), .completed, "the search took the keyboard")
    }

    @MainActor
    func testASwitchGivesTheInputLineTheKeyboard() throws {
        let app = openGames(Array(Self.games.prefix(2)))
        app.pressKey("1", modifierFlags: .command)
        showing(app, "Abandoned Realms", place: 1, of: 2)
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: app.textFields["Command"])
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed, "the input line took the keyboard")
    }

    @MainActor
    func testAPickInTheSwitcherGivesTheInputLineTheKeyboard() throws {
        let app = openGames(Array(Self.games.prefix(2)))
        title(app, Self.games[1], place: 2, of: 2).tap()
        XCTAssertTrue(switcher(app).waitForExistence(timeout: 10))
        row(app, Self.games[0]).tap()
        showing(app, Self.games[0], place: 1, of: 2)
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: app.textFields["Command"])
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed, "the input line took the keyboard")
    }

    @MainActor
    func testASwitchWithNoHardwareKeyboardLeavesTheTextInView() throws {
        let app = openGames(Array(Self.games.prefix(2)), InputUITests.noHardwareKeyboard)
        title(app, Self.games[1], place: 2, of: 2).tap()
        XCTAssertTrue(switcher(app).waitForExistence(timeout: 10))
        row(app, Self.games[0]).tap()
        showing(app, Self.games[0], place: 1, of: 2)
        let taken = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: app.textFields["Command"])
        taken.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [taken], timeout: 3), .completed, "the input line took the keyboard")
    }

    @MainActor
    func testTheMapInFrontStaysThereAcrossASwitchWithNoKeyboardOverIt() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "a phone's map in front")
        let app = openGames(Array(Self.games.prefix(2)))
        let map = app.navigationBars.buttons["Map"]
        map.tap()
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 5))
        app.pressKey("1", modifierFlags: .command)
        showing(app, "Abandoned Realms", place: 1, of: 2)
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 5))
        XCTAssertTrue(map.isSelected)
        let taken = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: app.textFields["Command"])
        taken.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [taken], timeout: 2), .completed, "the input line took the keyboard")
    }

    // Closed from the list, a game leaves the next one no switch: come to from the list, it shows its text, and the
    // keyboard waits for the input line
    @MainActor
    func testAGameComeToAfterACloseInTheListShowsItsTextWithoutTheKeyboard() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "a phone's map in front")
        let app = openGames(Array(Self.games.prefix(2)))
        app.navigationBars.buttons["Map"].tap()
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 5))
        backToList(app)
        closeFromList(app, Self.games[1])
        profileRow(app, Self.games[0]).tap()
        showing(app, Self.games[0], place: 1, of: 1)
        XCTAssertFalse(app.textFields["Find a room"].waitForExistence(timeout: 2), "the map is in front")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        // The last one closed too, with its map in front
        app.navigationBars.buttons["Map"].tap()
        XCTAssertTrue(app.textFields["Find a room"].waitForExistence(timeout: 5))
        backToList(app)
        closeFromList(app, Self.games[0])
        profileRow(app, Self.games[0]).tap()
        showing(app, Self.games[0], place: 1, of: 1)
        XCTAssertFalse(app.textFields["Find a room"].waitForExistence(timeout: 2), "the map is in front")
    }

    @MainActor
    func testControlTabAndCommandDigitsSwitch_withoutGoingRound() throws {
        let app = openGames()
        app.pressKey(.tab, modifierFlags: .control)
        showing(app, "3Kingdoms", place: 3)
        app.pressKey(.tab, modifierFlags: [.control, .shift])
        showing(app, "Achaea", place: 2)
        app.pressKey(.tab, modifierFlags: [.control, .shift])
        showing(app, "Abandoned Realms", place: 1)
        app.pressKey(.tab, modifierFlags: [.control, .shift])
        showing(app, "Abandoned Realms", place: 1)
        app.pressKey(.tab, modifierFlags: .control)
        showing(app, "Achaea", place: 2)
        app.pressKey("3", modifierFlags: .command)
        showing(app, "3Kingdoms", place: 3)
        app.pressKey("1", modifierFlags: .command)
        showing(app, "Abandoned Realms", place: 1)
    }
}
