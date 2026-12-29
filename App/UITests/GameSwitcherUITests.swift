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

    /// Types in the input line, then opens the switcher from it, by ⌥⌘C as a hardware keyboard does
    @MainActor
    private func openFromTheLine(_ app: XCUIApplication, typing key: String) {
        lineHasTheKeyboard(app)
        app.pressKey(key)
        app.pressKey("c", modifierFlags: [.command, .option])
        XCTAssertTrue(switcher(app).waitForExistence(timeout: 8))
    }

    @MainActor
    private func lineHasTheKeyboard(_ app: XCUIApplication) {
        let has = expectation(
            for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: app.textFields["Command"])
        wait(for: [has], timeout: 10)
    }

    @MainActor
    private func walkSwitcher(_ app: XCUIApplication, _ key: XCUIKeyboardKey, to name: String) {
        let cell = switcher(app).cells.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        for _ in 0..<4 where !cell.hasFocus { app.pressKey(key) }
        XCTAssertTrue(cell.hasFocus, "the arrows reach \(name)")
    }

    // Typed in, the input line kept the keys, and the list had none
    @MainActor
    func testAKeyboardAloneSwitchesAndClosesFromTheInputLine() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = openGames(Array(Self.games.prefix(2)), Self.lastingKeyboard)
        app.textFields["Command"].tap()

        openFromTheLine(app, typing: "l")
        walkSwitcher(app, .downArrow, to: "Achaea")
        walkSwitcher(app, .upArrow, to: "Abandoned Realms")
        app.pressKey(.return)
        showing(app, "Abandoned Realms", place: 1, of: 2)

        openFromTheLine(app, typing: "k")
        walkSwitcher(app, .downArrow, to: "Achaea")
        app.pressKey(.delete)
        XCTAssertTrue(app.buttons["Close game"].waitForExistence(timeout: 5), "Delete asks to close the game")
        app.pressKey(.downArrow)
        app.pressKey(.return)
        XCTAssertTrue(title(app, "Abandoned Realms", place: 1, of: 1).waitForExistence(timeout: 10))
        app.pressKey(.escape)
        XCTAssertTrue(switcher(app).waitForNonExistence(timeout: 5))
        lineHasTheKeyboard(app)
    }

    @MainActor
    func testTheInputLineHasTheKeyboardAgainAfterTheSwitcher() throws {
        let app = openGames(Array(Self.games.prefix(2)), Self.lastingKeyboard)
        let line = app.textFields["Command"]
        line.tap()
        openFromTheLine(app, typing: "l")
        app.pressKey(.escape)
        XCTAssertTrue(switcher(app).waitForNonExistence(timeout: 5))
        lineHasTheKeyboard(app)
        app.pressKey("k")
        let typed = expectation(for: NSPredicate(format: "value == 'lk'"), evaluatedWith: line)
        wait(for: [typed], timeout: 5)
    }

    // A secure field is emptied by the first key after the keyboard comes to it
    @MainActor
    func testAPasswordHalfTypedIsWholeAfterTheSwitcher() throws {
        let app = openGames(Array(Self.games.prefix(1)), Self.lastingKeyboard)
        let line = app.textFields["Command"]
        line.tap()
        line.typeText("Ann\n")
        let password = app.secureTextFields["Password"]
        XCTAssertTrue(password.waitForExistence(timeout: 10))
        password.tap()
        password.typeText("sec")
        app.pressKey("c", modifierFlags: [.command, .option])
        XCTAssertTrue(switcher(app).waitForExistence(timeout: 8))
        app.pressKey(.escape)
        XCTAssertTrue(switcher(app).waitForNonExistence(timeout: 5))
        password.typeText("ret")
        // Read as a dot for each letter, the last of which may still be on its way to the field
        let whole = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value MATCHES %@", ".{6}"), object: password)
        XCTAssertEqual(
            XCTWaiter().wait(for: [whole], timeout: 20), .completed,
            "\((password.value as? String)?.count ?? 0) letters of 6")
    }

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

    // On a phone too
    @MainActor
    func testAGameOpenedFromTheListIsTypedInWithAHardwareKeyboard() throws {
        let app = openGames(Array(Self.games.prefix(1)), Self.lastingKeyboard)
        lineHasTheKeyboard(app)
        app.pressKey("a")
        waitForText("a", in: app.textFields["Command"])
        // Again, though it is the game that was shown
        backToList(app)
        app.tapUncovered(profileRow(app, Self.games[0]))
        lineHasTheKeyboard(app)
    }

    // While the first one's line has it, and is giving it up
    @MainActor
    func testASecondGameOpenedIsTypedInToo() throws {
        let app = openGames(Array(Self.games.prefix(1)), Self.lastingKeyboard)
        lineHasTheKeyboard(app)
        backToList(app)
        app.tapUncovered(listedGame(app, Self.games[1]))
        XCTAssertTrue(title(app, Self.games[1], place: 2, of: 2).waitForExistence(timeout: 10))
        lineHasTheKeyboard(app)
        app.pressKey("a")
        waitForText("a", in: app.textFields["Command"])
    }

    // The arrows are the list's while it is over the game, and the line has the keys again once it is put away
    @MainActor
    func testTheListOverAGameHasTheKeyboard() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's list over the game")
        let app = openGames(Array(Self.games.prefix(1)), Self.lastingKeyboard)
        lineHasTheKeyboard(app)
        backToList(app)
        let left = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == false"), object: app.textFields["Command"])
        XCTAssertEqual(XCTWaiter.wait(for: [left], timeout: 5), .completed, "the line has the keyboard still")
        app.pressKey("a")
        // Its placeholder, or nothing, as it is just left
        let under = app.textFields["Command"].value as? String ?? ""
        XCTAssertTrue(["", "Command"].contains(under), "typed under the list: \(under)")
        let game = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.4))
        game.tap()
        lineHasTheKeyboard(app)
        // Another field typed in has them back, and not the line, which would send the rest
        app.pressKey("f", modifierFlags: .command)
        let search = app.textFields["Search the game's text"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        app.pressKey("w")
        waitForText("w", in: search)
        backToList(app)
        game.tap()
        let back = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: search)
        XCTAssertEqual(XCTWaiter.wait(for: [back], timeout: 5), .completed, "the search has the keyboard again")

        // By the switcher's Open another game too, which had taken them first
        app.pressKey("c", modifierFlags: [.command, .option])
        let another = app.buttons["Open another game"].firstMatch
        XCTAssertTrue(another.waitForExistence(timeout: 8))
        another.tap()
        XCTAssertTrue(another.waitForNonExistence(timeout: 5))
        game.tap()
        let again = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: search)
        XCTAssertEqual(XCTWaiter.wait(for: [again], timeout: 5), .completed, "the search has it after the switcher")
        waitForText("w", in: search)
    }

    @MainActor
    func testTheLineHasTheHardwareKeyboardOnceTheTourHasGone() throws {
        let app = XCUIApplication()
        // As `launch`, but for the tour
        app.launchArguments +=
            Self.lastingKeyboard + Self.fakeEngine + Self.noNotificationsExplanation + Self.noCallouts + Self.reset
        app.launch()
        app.tapUncovered(listedGame(app, Self.games[0]))
        let welcome = app.staticTexts["Welcome to Mudlet!"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 30))
        app.pressKey("a")
        app.pressKey(.escape)
        XCTAssertTrue(welcome.waitForNonExistence(timeout: 10))
        lineHasTheKeyboard(app)
        app.pressKey("b")
        // Not the one typed over the tour
        waitForText("b", in: app.textFields["Command"])
    }

    @MainActor
    func testAGameOpenedWithNoHardwareKeyboardLeavesTheTextInView() throws {
        let app = openGames(Array(Self.games.prefix(1)), InputUITests.noHardwareKeyboard)
        let taken = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: app.textFields["Command"])
        taken.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [taken], timeout: 3), .completed, "the input line took the keyboard")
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
