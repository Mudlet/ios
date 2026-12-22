import XCTest

final class ProfileListUITests: UITestCase {
    @MainActor
    func testAGameIsHiddenBySwipeAndShownAgain() throws {
        let app = launch()
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(game.waitForExistence(timeout: 10))

        game.swipeLeft()
        app.buttons["Hide"].tap()
        XCTAssertFalse(game.waitForExistence(timeout: 2))

        let showHidden = app.buttons["Show 1 hidden game"]
        scrollTo(showHidden, in: app)
        showHidden.tap()
        XCTAssertTrue(app.buttons["Show fewer games"].waitForExistence(timeout: 5))
        screenshot(app, named: "profile-list-hidden-game")
        try audit(app)

        scrollTo(game, in: app)
        // On its row, as well as its swipe's Show and its menu's
        app.buttons["Show Abandoned Realms in More games"].tap()
        XCTAssertFalse(showHidden.waitForExistence(timeout: 2))

        relaunchKeepingState(app)
        XCTAssertTrue(game.waitForExistence(timeout: 10))
    }

    @MainActor
    func testAHiddenGameStaysHiddenAfterARestart() throws {
        let app = launch()
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.swipeLeft()
        app.buttons["Hide"].tap()

        relaunchKeepingState(app)
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        XCTAssertFalse(game.waitForExistence(timeout: 2))
    }

    // The way a trackpad or mouse reaches it, by a right click, which a long press stands in for here
    @MainActor
    func testAGameIsHiddenAndShownFromItsContextMenu() throws {
        let app = launch()
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.press(forDuration: 1.5)
        let hide = app.buttons["Hide"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        hide.tap()
        XCTAssertFalse(game.waitForExistence(timeout: 2))

        let showHidden = app.buttons["Show 1 hidden game"]
        scrollTo(showHidden, in: app)
        showHidden.tap()
        scrollTo(game, in: app)
        game.press(forDuration: 1.5)
        let show = app.buttons["Show"]
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        show.tap()
        XCTAssertFalse(showHidden.waitForExistence(timeout: 2))
    }

    // An iPad held upright has room for the list or the game's side, not both: the list while there is no game
    @MainActor
    func testAnIPadShowsTheListWhileNoGameIsShown() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's two columns")
        let app = launch()
        let add = app.buttons["Add a game"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        screenshot(app, named: "profile-list-at-the-start")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        XCTAssertTrue(add.waitForNonExistence(timeout: 5), "the game has the screen")
    }

    // A hardware keyboard: Tab into the list, the arrows past the first game, Return opens the one focused
    @MainActor
    func testTheArrowKeysWalkTheGamesAndReturnOpensOne() throws {
        // An iPhone moves no keyboard focus without Full Keyboard Access
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch()
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '3Kingdoms'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        app.pressKey(.tab)
        app.pressKey(.downArrow)
        app.pressKey(.downArrow)
        app.pressKey(.return)
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["3Kingdoms"].exists)
    }

    @MainActor
    func testHidingAGameOffersUndo() throws {
        for (name, arguments) in [
            ("", [String]()), ("-largest-text", Self.largestText), ("-right-to-left", Self.rightToLeft),
        ] {
            let app = launch(arguments)
            let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
            // Below the welcome at the largest text size
            scrollTo(game, in: app)
            XCTAssertTrue(game.waitForExistence(timeout: 10))
            // The row's actions are at its end, which right to left is its left
            if name == "-right-to-left" { game.swipeRight() } else { game.swipeLeft() }
            app.buttons["Hide"].tap()
            let hidden = app.staticTexts["Abandoned Realms hidden"]
            XCTAssertTrue(hidden.waitForExistence(timeout: 5))
            screenshot(app, named: "profile-list-hidden-undo" + name)
            let undo = app.buttons["Undo"]
            // Its text and button, with its padding round them
            try audit(app, under: hidden.frame.union(undo.frame).insetBy(dx: -16, dy: -12))
            undo.tap()
            XCTAssertTrue(hidden.waitForNonExistence(timeout: 5))
            // Above, if anywhere: the audit draws the text at other sizes, which can leave the list much further down. Past
            // it to the top, if a fast swipe goes over it, then down to it
            for _ in 0..<20 where app.uncovered(game) == nil { app.swipeDown() }
            scrollTo(game, in: app)
            XCTAssertTrue(game.exists)
        }
    }

    // No time limit: Undo goes as the list is used, or as the game is shown again another way
    @MainActor
    func testUndoStaysUntilTheListIsUsed() throws {
        let app = launch()
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.swipeLeft()
        app.buttons["Hide"].tap()
        let hidden = app.staticTexts["Abandoned Realms hidden"]
        XCTAssertTrue(hidden.waitForExistence(timeout: 5))
        XCTAssertFalse(hidden.waitForNonExistence(timeout: 12))

        let second = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Achaea'")).firstMatch
        second.swipeLeft()
        app.buttons["Hide"].tap()
        XCTAssertTrue(app.staticTexts["Achaea hidden"].waitForExistence(timeout: 5))
        XCTAssertFalse(hidden.exists)

        let showHidden = app.buttons["Show 2 hidden games"]
        scrollTo(showHidden, in: app)
        showHidden.tap()
        let achaea = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Achaea'")).firstMatch
        scrollTo(achaea, in: app)
        achaea.swipeLeft()
        app.buttons["Show"].tap()
        XCTAssertTrue(app.staticTexts["Achaea hidden"].waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testAListedGamesDetailsConnectIt_andCloseDoesNot() throws {
        let app = launch()
        let about = app.buttons["About Abandoned Realms"]
        XCTAssertTrue(about.waitForExistence(timeout: 10))
        about.tap()
        let close = app.buttons["Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Abandoned Realms"].waitForExistence(timeout: 2))
        XCTAssertFalse(profileRow(app, "Abandoned Realms").exists)

        about.tap()
        let connect = app.buttons["Connect"]
        XCTAssertTrue(connect.waitForExistence(timeout: 10))
        connect.tap()
        XCTAssertTrue(app.navigationBars["Abandoned Realms"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        backToList(app)
        XCTAssertTrue(profileRow(app, "Abandoned Realms").waitForExistence(timeout: 10))
    }

    // Android's row of a profile has its Edit; the swipe and the menu have it still
    @MainActor
    func testAGamesRowHasItsEdit() throws {
        let app = launch()
        let listed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(listed.waitForExistence(timeout: 10))
        listed.tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        backToList(app)
        let edit = app.buttons["Edit Abandoned Realms"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(edit.frame.width, 44)
        XCTAssertGreaterThanOrEqual(edit.frame.height, 44)
        screenshot(app, named: "profile-list-edit")
        edit.tap()
        XCTAssertTrue(app.switches["Diagonal directions on the movement pad"].waitForExistence(timeout: 10))
    }

    // An open game atop the list shows it and closes after asking; its profile deleted, the game is offered again
    @MainActor
    func testOpenGamesAtopTheList_andADeletedGameStays() throws {
        let app = launch()
        let listed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(listed.waitForExistence(timeout: 10))
        listed.tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))

        backToList(app)
        let open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms, Connected'"))
            .firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Open games"].exists)
        XCTAssertTrue(open.isSelected)
        screenshot(app, named: "profile-list-open-games")
        // The game's address, which the audit takes for cut, shown whole: `misreadRowTexts`
        try audit(app, waiving: true)
        open.tap()
        XCTAssertTrue(app.navigationBars["Abandoned Realms"].waitForExistence(timeout: 10))

        backToList(app)
        app.buttons["Close Abandoned Realms"].tap()
        let close = app.buttons["Close game"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(open.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Open games"].exists)

        let row = profileRow(app, "Abandoned Realms")
        row.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        // An action sheet on an iPhone, a popover on an iPad
        let onSheet = app.sheets.firstMatch.waitForExistence(timeout: 5)
        let confirm = onSheet ? app.sheets.buttons["Delete"] : app.popovers.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        let stays = NSPredicate(format: "label BEGINSWITH 'Removed everything saved for Abandoned Realms.'")
        XCTAssertTrue(app.staticTexts.matching(stays).firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(listed.exists)
        XCTAssertFalse(profileRow(app, "Abandoned Realms").exists)
        screenshot(app, named: "profile-list-deleted-game-stays")
        try audit(app)

        listed.tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        backToList(app)
        XCTAssertFalse(app.staticTexts.matching(stays).firstMatch.exists)
    }
}
