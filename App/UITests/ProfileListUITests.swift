import XCTest

final class ProfileListUITests: UITestCase {
    @MainActor
    func testAGameIsHiddenBySwipeAndShownAgain() throws {
        let app = launch()
        let game = listedGame(app, "Abandoned Realms")

        swipe(game, for: "Hide", in: app)
        XCTAssertFalse(game.waitForExistence(timeout: 2))

        let showHidden = app.buttons["Show 1 hidden game"]
        scrollTo(showHidden, in: app)
        showHidden.tap()
        XCTAssertTrue(app.buttons["Show fewer games"].waitForExistence(timeout: 5))
        screenshot(app, named: "profile-list-hidden-game")
        try audit(app)

        scrollTo(game, in: app)
        // On its row, as well as its swipe's Show and its menu's
        app.buttons["Show Abandoned Realms again"].tap()
        XCTAssertFalse(showHidden.waitForExistence(timeout: 2))

        relaunchKeepingState(app)
        XCTAssertTrue(listedGame(app, "Abandoned Realms").exists)
    }

    @MainActor
    func testAHiddenGameStaysHiddenAfterARestart() throws {
        let app = launch()
        let game = listedGame(app, "Abandoned Realms")
        swipe(game, for: "Hide", in: app)

        relaunchKeepingState(app)
        // The game after it, where it would be
        XCTAssertTrue(listedGame(app, "Accursed Lands").exists)
        XCTAssertFalse(game.waitForExistence(timeout: 2))
    }

    // The way a trackpad or mouse reaches it, by a right click, which a long press stands in for here
    @MainActor
    func testAGameIsHiddenAndShownFromItsContextMenu() throws {
        let app = launch()
        let game = listedGame(app, "Abandoned Realms")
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

    // A hardware keyboard alone, on an iPad: an iPhone moves no keyboard focus without Full Keyboard Access
    @MainActor
    func testTheArrowKeysWalkTheGamesAndReturnOpensOne() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(Self.lastingKeyboard)
        walk(.downArrow, to: "3Kingdoms", in: app)
        walk(.downArrow, to: "Aardwolf", in: app)
        walk(.upArrow, to: "3Scapes", in: app)
        app.pressKey(.return)
        XCTAssertTrue(app.navigationBars["3Scapes"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testTheArrowKeysReachAddAGameAndReturnPressesIt() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(Self.lastingKeyboard)
        walk(.downArrow, to: "3Kingdoms", in: app)
        // Up to the welcome's buttons, whose focus XCTest does not tell of
        app.pressKey(.upArrow)
        app.pressKey(.leftArrow)
        app.pressKey(.return)
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 5), "Return presses Add a game")
    }

    @MainActor
    func testTheArrowKeysGoFromTheSearchToWhatItFound() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(Self.lastingKeyboard)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("achaea")
        walk(.downArrow, to: "Achaea", in: app)
        app.pressKey(.return)
        XCTAssertTrue(app.navigationBars["Achaea"].waitForExistence(timeout: 10))
    }

    // The search the player was in is still there under the sheet, and must take neither the tap nor the key
    @MainActor
    func testOneTapClosesTheSettingsOpenedFromTheSearch() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(Self.lastingKeyboard)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        app.pressKey(",", modifierFlags: .command)
        let settings = app.navigationBars["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(settings.waitForNonExistence(timeout: 5), "one tap on Close closes the settings")
    }

    @MainActor
    func testOneEscCancelsAGameAddedFromTheSearch() throws {
        try oneEscCancels(typing: "")
    }

    @MainActor
    func testOneEscCancelsAGameAddedFromTheSearch_andKeepsItsText() throws {
        try oneEscCancels(typing: "achaea")
    }

    @MainActor
    private func oneEscCancels(typing text: String) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(Self.lastingKeyboard)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        if !text.isEmpty { search.typeText(text) }
        app.pressKey("n", modifierFlags: .command)
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        app.pressKey(.escape)
        XCTAssertTrue(name.waitForNonExistence(timeout: 5), "one Esc closes the editor")
        if !text.isEmpty { XCTAssertEqual(search.value as? String, text) }
    }

    @MainActor
    func testAKeyboardAloneGoesToFindAGameAndBack() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(Self.lastingKeyboard)
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        backToList(app)
        walk(.downArrow, to: "Find a game", in: app)
        app.pressKey(.return)
        XCTAssertTrue(app.navigationBars["Find a game"].waitForExistence(timeout: 5))
        walk(.downArrow, to: "3Kingdoms", in: app)
        app.pressKey(.escape)
        XCTAssertTrue(app.navigationBars["My games"].waitForExistence(timeout: 5))
    }

    // Delete and Return on an open game's row, then on the large game's Play, whose focus XCTest does not tell of
    @MainActor
    func testAKeyboardAloneClosesAndPlaysTheGames() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(Self.lastingKeyboard)
        for game in ["Abandoned Realms", "Achaea"] {
            app.tapUncovered(listedGame(app, game))
            XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
            backToList(app)
        }
        let confirm = app.buttons["Close game"]
        walk(.downArrow, to: "Abandoned Realms", in: app)
        app.pressKey(.delete)
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Delete asks to close the game")
        app.pressKey(.downArrow)
        app.pressKey(.return)
        XCTAssertTrue(app.buttons["Play Abandoned Realms"].waitForExistence(timeout: 10))

        for _ in 0..<4 where !confirm.exists {
            app.pressKey(.upArrow)
            app.pressKey(.delete)
        }
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "the arrows reach the large game, and Delete closes it")
        app.pressKey(.downArrow)
        app.pressKey(.return)
        let connected = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Achaea, Connected'")).firstMatch
        XCTAssertTrue(connected.waitForNonExistence(timeout: 10))
        // Its title, as the list goes when the game comes
        let title = app.buttons["Achaea, Connected, game 1 of 1"]
        for _ in 0..<4 where !title.exists {
            app.pressKey(.upArrow)
            app.pressKey(.return)
            _ = title.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(title.exists, "Return plays the large game")
    }

    // Mudlet's games are behind Find a game once the player has one of their own; a search there finds by name, then
    // by what a game says of itself, and Back, or the way a game came, goes to the player's own
    @MainActor
    func testFindAGameSearchesAndBackGoesToThePlayersGames() throws {
        let app = launch()
        XCTAssertTrue(app.navigationBars["Find a game"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Welcome to Mudlet"].exists)
        XCTAssertFalse(app.navigationBars.buttons["Back"].exists, "there are no games of the player's to go back to")
        addAGame(app)
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 10))
        enter("Test Game", in: app.textFields["Name"])
        enter("fake.example", in: app.textFields["Address"])
        app.buttons["Save"].tap()

        let mine = app.navigationBars["My games"]
        XCTAssertTrue(mine.waitForExistence(timeout: 10))
        XCTAssertTrue(profileRow(app, "Test Game").exists)
        XCTAssertFalse(app.staticTexts["Last played"].exists, "it was never played")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Find a game'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Find a game"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Welcome to Mudlet"].exists)
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("achaea")
        let achaea = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Achaea'")).firstMatch
        XCTAssertTrue(achaea.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '3Kingdoms'")).firstMatch.exists)
        screenshot(app, named: "find-a-game-search")
        search.typeText("zzz")
        XCTAssertTrue(app.staticTexts["No game matches “achaeazzz”."].waitForExistence(timeout: 5))
        // As a player does who finds no game: the search is no cover over the screen
        app.pressKey("n", modifierFlags: .command)
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 10))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.textFields["Name"].waitForNonExistence(timeout: 10))
        search.tap()
        for _ in 0..<3 { search.typeText(XCUIKeyboardKey.delete.rawValue) }
        XCTAssertTrue(achaea.waitForExistence(timeout: 5))
        achaea.tap()
        XCTAssertTrue(app.navigationBars["Achaea"].waitForExistence(timeout: 10))
        backToList(app)
        XCTAssertTrue(mine.waitForExistence(timeout: 10), "a game added goes back to the player's own")

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Find a game'")).firstMatch.tap()
        app.navigationBars["Find a game"].buttons["Back"].tap()
        XCTAssertTrue(mine.waitForExistence(timeout: 5))
    }

    // In the app's menu, as their rows can be out of view, and not while a game is over the start screen
    @MainActor
    func testCommandNAddsAGameFromTheStartScreenAlone() throws {
        let app = launch()
        XCTAssertTrue(app.startBar.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "Add a game").count, 1, "one button to VoiceOver")
        app.pressKey("n", modifierFlags: .command)
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 10))

        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        app.pressKey("n", modifierFlags: .command)
        XCTAssertFalse(name.waitForExistence(timeout: 3))
    }

    // Disconnected, Play goes to the game as it is, and Reconnect connects it
    @MainActor
    func testADisconnectedGameReconnectsFromTheStartScreen() throws {
        let app = launch()
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        app.buttons["Game"].tap()
        app.buttons["Disconnect from Abandoned Realms"].tap()
        XCTAssertTrue(app.buttons["Connect to Abandoned Realms"].waitForExistence(timeout: 10))
        backToList(app)
        XCTAssertTrue(app.staticTexts["Abandoned Realms, Disconnected"].waitForExistence(timeout: 10))
        let reconnect = app.buttons["Reconnect to Abandoned Realms"]
        XCTAssertTrue(reconnect.exists)
        screenshot(app, named: "start-screen-reconnect")
        try audit(app)
        reconnect.tap()
        XCTAssertTrue(app.navigationBars["Abandoned Realms"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Connect to Abandoned Realms"].waitForNonExistence(timeout: 10))
    }

    // The player's own games: the one in front large, another open and one that is not in rows under it
    @MainActor
    func testTheGameInFrontIsLargeAndTheOthersAreRowsUnderIt() throws {
        for (name, arguments) in [
            ("", [String]()), ("-largest-text", Self.largestText), ("-double-length", Self.doubleLength),
            ("-right-to-left", Self.rightToLeft),
        ] {
            let app = launch(arguments)
            for game in ["Abandoned Realms", "Achaea"] {
                app.tapUncovered(listedGame(app, game))
                XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
                backToList(app)
            }
            let large = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Achaea, Connected'")).firstMatch
            XCTAssertTrue(large.waitForExistence(timeout: 10))
            let other = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Abandoned Realms, Connected'"))
                .firstMatch
            screenshot(app, named: "start-screen-two-open" + name)
            try audit(app, waiving: true, atTheLargest: name == "-largest-text")
            scrollTo(other, in: app)
            XCTAssertTrue(other.exists)
            scrollTo(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Find a game'")).firstMatch, in: app)
            screenshot(app, named: "start-screen-two-open-foot" + name)
            try audit(app, waiving: true, atTheLargest: name == "-largest-text")
            // Closed, its row is one of the player's others, whose name has the row's width at the largest size too
            if name == "-largest-text" {
                let close = app.buttons["Close Abandoned Realms"]
                scrollEitherWay(to: close, in: app)
                close.tap()
                let confirm = app.sheets.firstMatch.waitForExistence(timeout: 5) ? app.sheets : app.popovers
                confirm.buttons["Close game"].tap()
                let closed = app.buttons["Play Abandoned Realms"]
                XCTAssertTrue(closed.waitForExistence(timeout: 10))
                scrollEitherWay(to: closed, in: app)
                screenshot(app, named: "start-screen-other-game" + name)
                try audit(app, waiving: true, atTheLargest: true)
            }
        }
    }

    @MainActor
    func testHidingAGameOffersUndo() throws {
        for (name, arguments) in [
            ("", [String]()), ("-largest-text", Self.largestText), ("-right-to-left", Self.rightToLeft),
        ] {
            let app = launch(arguments)
            let game = listedGame(app, "Abandoned Realms")
            // Below the welcome at the largest text size
            scrollTo(game, in: app)
            XCTAssertTrue(game.waitForExistence(timeout: 10))
            // The row's actions are at its end, which right to left is its left
            swipe(game, for: "Hide", in: app, rightToLeft: name == "-right-to-left")
            let hidden = app.staticTexts["Abandoned Realms hidden"]
            XCTAssertTrue(hidden.waitForExistence(timeout: 5))
            screenshot(app, named: "profile-list-hidden-undo" + name)
            let undo = app.buttons["Undo"]
            // Its text and button, with its padding round them
            try audit(app, under: hidden.frame.union(undo.frame).insetBy(dx: -16, dy: -12))
            undo.tap()
            XCTAssertTrue(hidden.waitForNonExistence(timeout: 5))
            // Above, if anywhere: the audit draws the text at other sizes, which can leave the list anywhere below, half
            // its games away in main's run 51102693144. Past it to the top, if a fast swipe goes over it, then down to it
            let top = app.staticTexts["Welcome to Mudlet"]
            for _ in 0..<40 where app.uncovered(game) == nil && app.uncovered(top) == nil {
                app.scrolled.swipeDown(velocity: .fast)
            }
            scrollTo(game, in: app)
            XCTAssertTrue(game.exists)
        }
    }

    // No time limit: Undo goes as the list is used, or as the game is shown again another way
    @MainActor
    func testUndoStaysUntilTheListIsUsed() throws {
        let app = launch()
        let first = listedGame(app, "Abandoned Realms")
        swipe(first, for: "Hide", in: app)
        let hidden = app.staticTexts["Abandoned Realms hidden"]
        XCTAssertTrue(hidden.waitForExistence(timeout: 5))
        XCTAssertFalse(hidden.waitForNonExistence(timeout: 12))

        let second = listedGame(app, "Achaea")
        swipe(second, for: "Hide", in: app)
        XCTAssertTrue(app.staticTexts["Achaea hidden"].waitForExistence(timeout: 5))
        XCTAssertFalse(hidden.exists)

        let showHidden = app.buttons["Show 2 hidden games"]
        scrollTo(showHidden, in: app)
        showHidden.tap()
        let achaea = listedGame(app, "Achaea")
        swipe(achaea, for: "Show", in: app)
        XCTAssertTrue(app.staticTexts["Achaea hidden"].waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testAListedGamesDetailsConnectIt_andCloseDoesNot() throws {
        let app = launch()
        let about = app.buttons["About Abandoned Realms"]
        scrollTo(about, in: app)
        XCTAssertTrue(about.waitForExistence(timeout: 10))
        // Beside the summary's last line, well under the ⓘ, where a tap that missed it would add the game and connect
        about.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 65)).tap()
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

    // The tap ends the search too, and an iPad's list then took it for the row's as well
    @MainActor
    func testATapOnDetailsWithTheSearchOpenDoesNotConnect() throws {
        let app = launch()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        let about = app.buttons["About 3Kingdoms"]
        XCTAssertTrue(about.waitForExistence(timeout: 10))
        about.tap()
        let connect = app.buttons["Connect"]
        XCTAssertTrue(connect.waitForExistence(timeout: 10))
        // From behind them, a game would not be seen
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(connect.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 3))
    }

    // One that comes down and lifts elsewhere, with no move between, as a swipe reaches an app too busy to follow it
    @MainActor
    func testASwipeAllAtOnceDoesNotConnectAGame_andATapAfterItDoes() throws {
        let app = launch()
        let game = listedGame(app, "Abandoned Realms")
        game.swipeLeft(velocity: 25_000)
        let welcome = app.staticTexts["Welcome to Fake MUD!"]
        XCTAssertFalse(welcome.waitForExistence(timeout: 5))
        app.tapUncovered(game)
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
    }

    // Android's row of a profile has its Edit; the swipe and the menu have it still
    @MainActor
    func testAGamesRowHasItsEdit() throws {
        let app = launch()
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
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

    // The game in front shows from the start screen and closes after asking, then as the one last played; its profile
    // deleted, the game is offered again
    @MainActor
    func testTheGameInFrontAtopTheStartScreen_andADeletedGameStays() throws {
        let app = launch()
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))

        backToList(app)
        let open = app.staticTexts["Abandoned Realms, Connected"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Open games"].exists, "no other is open")
        XCTAssertTrue(open.isSelected)
        XCTAssertFalse(app.buttons["Reconnect to Abandoned Realms"].exists)
        screenshot(app, named: "profile-list-open-games")
        try audit(app)
        profileRow(app, "Abandoned Realms").tap()
        XCTAssertTrue(app.navigationBars["Abandoned Realms"].waitForExistence(timeout: 10))

        backToList(app)
        app.buttons["Close Abandoned Realms"].tap()
        let close = app.buttons["Close game"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(open.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Abandoned Realms, Last played"].waitForExistence(timeout: 5))
        screenshot(app, named: "start-screen-last-played")

        let row = profileRow(app, "Abandoned Realms")
        swipe(row, for: "Delete", in: app)
        // An action sheet on an iPhone, a popover on an iPad
        let onSheet = app.sheets.firstMatch.waitForExistence(timeout: 5)
        let confirm = onSheet ? app.sheets.buttons["Delete"] : app.popovers.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        let stays = NSPredicate(format: "label BEGINSWITH 'Removed everything saved for Abandoned Realms.'")
        XCTAssertTrue(app.staticTexts.matching(stays).firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Find a game"].exists, "no games of the player's are left")
        XCTAssertFalse(profileRow(app, "Abandoned Realms").exists)
        screenshot(app, named: "profile-list-deleted-game-stays")
        try audit(app)

        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        backToList(app)
        XCTAssertFalse(app.staticTexts.matching(stays).firstMatch.exists)
    }
}
