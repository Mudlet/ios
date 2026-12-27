import XCTest

final class ProfilesUITests: UITestCase {
    @MainActor
    func testAGameIsAddedConnectedAndDeleted() throws {
        let app = launch()
        addAGame(app)
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        enter("Test Game", in: name)
        enter("fake.example", in: app.textFields["Address"])
        let password = app.secureTextFields["Password"]
        password.tap()
        password.typeText("secret")
        // iOS's offer of a strong password would take the letters after the first
        XCTAssertEqual((password.value as? String)?.count, 6, "each letter typed, as a dot")
        screenshot(app, named: "profile-editor-new")
        try audit(app)
        app.buttons["Save"].tap()

        let row = profileRow(app, "Test Game")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        let input = app.textFields["Command"]
        input.tap()
        input.typeText("Ann\n")
        XCTAssertTrue(app.secureTextFields["Password"].waitForExistence(timeout: 10))
        screenshot(app, named: "game-screen-password")
        try audit(app)

        backToList(app)
        swipe(row, for: "Edit", in: app)
        let stored = app.staticTexts["A password is stored for this game. Type a new one to replace it."]
        XCTAssertTrue(stored.waitForExistence(timeout: 10))
        let delete = app.buttons["Delete"]
        scrollTo(delete, in: app)
        XCTAssertFalse(delete.isEnabled)
        screenshot(app, named: "profile-editor-open-game")
        app.buttons["Cancel"].tap()
    }

    @MainActor
    func testAGameThatIsNotOpenIsDeleted() throws {
        let app = launch()
        addAGame(app)
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        enter("Test Game", in: name)
        enter("fake.example", in: app.textFields["Address"])
        app.buttons["Save"].tap()

        let row = profileRow(app, "Test Game")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        swipe(row, for: "Delete", in: app)
        // An action sheet on an iPhone, a popover on an iPad
        let onSheet = app.sheets.firstMatch.waitForExistence(timeout: 5)
        let confirm = onSheet ? app.sheets.buttons["Delete"] : app.popovers.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertFalse(row.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Welcome to Mudlet"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAListedGameIsAddedAndConnectedByATap() throws {
        let app = launch()
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.navigationBars["Abandoned Realms"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))

        backToList(app)
        XCTAssertTrue(app.navigationBars["My games"].waitForExistence(timeout: 10))
        XCTAssertTrue(profileRow(app, "Abandoned Realms").exists)
        // Its address is the game's, in its editor alone
        app.buttons["Edit Abandoned Realms"].tap()
        let address = app.textFields["Address"]
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        XCTAssertEqual(address.value as? String, "abandonedrealms.com")
        XCTAssertEqual(app.textFields["Port"].value as? String, "9000")
    }

    @MainActor
    func testTheEditorSaysWhySaveIsOffAndReturnSaves() throws {
        let app = launch()
        addAGame(app)
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        enter("Test Game", in: name)
        XCTAssertTrue(app.staticTexts["The game's address, like game.example.com"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        try audit(app)

        app.textFields["Address"].tap()
        app.textFields["Address"].typeText("fake.example\n")
        let row = profileRow(app, "Test Game")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
    }

    @MainActor
    func testASwipeDownClosesTheEditorOnlyWithNothingToLose() throws {
        let app = launch()
        addAGame(app)
        let bar = app.navigationBars["New game"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        let foot = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98))
        let head = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        head.press(forDuration: 0.1, thenDragTo: foot)
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "nothing was typed")
        addAGame(app)
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        enter("Test Game", in: name)
        head.press(forDuration: 0.1, thenDragTo: foot)
        let question = app.alerts["Discard your changes?"]
        XCTAssertTrue(question.waitForExistence(timeout: 5), "what was typed is asked about")
        screenshot(app, named: "editor-swiped-down-with-changes")
        try audit(app)
        question.buttons["Keep Editing"].tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Test Game")
        head.press(forDuration: 0.1, thenDragTo: foot)
        XCTAssertTrue(question.waitForExistence(timeout: 5), "asked each time")
        question.buttons["Discard Changes"].tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "Discard closes it")
        // The start screen knows that it went
        addAGame(app)
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        XCTAssertNotEqual(name.value as? String, "Test Game")
    }

    @MainActor
    func testReturnInThePortSavesThePortTyped() throws {
        let app = launch()
        addAGame(app)
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        enter("Test Game", in: name)
        enter("fake.example", in: app.textFields["Address"])
        let port = app.textFields["Port"]
        // A double tap selects the 23 a new game starts with, wherever the caret would land
        port.doubleTap()
        port.typeText("4000")
        // A hardware keyboard's Return: the number pad has none
        app.pressKey(.return)
        XCTAssertTrue(profileRow(app, "Test Game").waitForExistence(timeout: 10))
        app.buttons["Edit Test Game"].tap()
        XCTAssertTrue(port.waitForExistence(timeout: 10))
        XCTAssertEqual(port.value as? String, "4000")
    }

    @MainActor
    func testTheEditorAtTheLargestTextSizeAndRightToLeft() throws {
        for (name, arguments) in [("largest-text", Self.largestText), ("right-to-left", Self.rightToLeft)] {
            let app = launch(arguments)
            addAGame(app)
            XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 10))
            screenshot(app, named: "profile-editor-" + name)
            try audit(app)
        }
    }

    @MainActor
    func testAGameOpensOfflineAndItsProxyIsSetWhileItIsOpen() throws {
        try openOfflineAndSetTheProxy("", [])
    }

    @MainActor
    func testAGameOpensOfflineAndItsProxyIsSetAtTheLargestTextSize() throws {
        try openOfflineAndSetTheProxy("-largest-text", Self.largestText)
    }

    @MainActor
    private func openOfflineAndSetTheProxy(_ name: String, _ arguments: [String]) throws {
        let app = launch(arguments)
        addAGame(app)
        let gameName = app.textFields["Name"]
        XCTAssertTrue(gameName.waitForExistence(timeout: 10))
        enter("Test Game", in: gameName)
        enter("fake.example", in: app.textFields["Address"])
        app.buttons["Save"].tap()

        let row = profileRow(app, "Test Game")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        scrollTo(row, in: app)
        swipe(row, for: "Edit", in: app)
        let whileOpen = app.staticTexts["A game's proxy can be set while the game is open."]
        // Both ways, as one swipe of an iPad's sheet, shorter than a phone's screen, can take a row from under its foot
        // to past its top
        scrollTo(whileOpen, in: app)
        scrollEitherWay(to: whileOpen, in: app)
        XCTAssertTrue(whileOpen.waitForExistence(timeout: 10))
        // Under it, and not there at the largest text size until scrolled to
        let password = app.secureTextFields["Proxy password"]
        scrollTo(password, in: app)
        scrollEitherWay(to: password, in: app)
        XCTAssertTrue(password.exists)
        XCTAssertFalse(app.switches["Connect through a proxy"].exists)
        let openOffline = app.buttons["Open offline"]
        scrollTo(openOffline, in: app)
        screenshot(app, named: "profile-editor-closed-game" + name)
        try audit(app, atTheLargest: !name.isEmpty, growing: Self.profileEditorsLowRows)
        scrollEitherWay(to: openOffline, in: app)
        openOffline.tap()

        XCTAssertTrue(app.navigationBars["Test Game"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 2))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        scrollTo(row, in: app)
        swipe(row, for: "Edit", in: app)
        let use = app.switches["Connect through a proxy"]
        scrollTo(use, in: app)
        XCTAssertTrue(use.waitForExistence(timeout: 10))
        // Since iOS 15 a Form's Toggle turns only by its switch, inside the element its label names
        let knob = use.switches.firstMatch
        (knob.exists ? knob : use).tap()
        // Under the proxy's fields, and so below the screen's foot
        let hostNeeded = app.staticTexts["Type the proxy's address to connect through it."]
        scrollTo(hostNeeded, in: app)
        XCTAssertTrue(hostNeeded.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        let host = app.textFields["Proxy address"]
        scrollEitherWay(to: host, in: app)
        host.tap()
        host.typeText("proxy.example")
        let port = app.textFields["Proxy port"]
        scrollTo(port, in: app)
        port.tap()
        port.typeText("1080")
        XCTAssertTrue(app.buttons["Save"].isEnabled)
        // At the largest size XCTest's audit never ends while the number pad shows, the app idle (runs 50927054937 and
        // 50936823989): it is audited opened again, below
        if name.isEmpty {
            screenshot(app, named: "profile-editor-proxy")
            try audit(app, growing: Self.profileEditorsLowRows)
        }
        let save = app.buttons["Save"]
        save.tap()
        // An iPad's number pad is a popover, which the first tap outside it only closes; the whole keyboard can come up
        // then, and move the sheet from under the second
        for _ in 0..<2 where !save.waitForNonExistence(timeout: 5) { save.tap() }
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))

        XCTAssertTrue(row.waitForExistence(timeout: 10))
        scrollTo(row, in: app)
        swipe(row, for: "Edit", in: app)
        let savedHost = app.textFields["Proxy address"]
        scrollTo(savedHost, in: app)
        XCTAssertTrue(savedHost.waitForExistence(timeout: 10))
        XCTAssertEqual(savedHost.value as? String, "proxy.example")
        // Under the address, which an iPad's sheet has at its foot, and so made only once scrolled to
        let savedPort = app.textFields["Proxy port"]
        scrollTo(savedPort, in: app)
        XCTAssertEqual(savedPort.value as? String, "1080")
        if !name.isEmpty {
            screenshot(app, named: "profile-editor-proxy" + name)
            try audit(app, atTheLargest: true, growing: Self.profileEditorsLowRows)
        }
        app.buttons["Cancel"].tap()
    }

    @MainActor
    func testTheEditorSaysThePasswordGoesUnencryptedWhileTlsIsOff() throws {
        let app = launch()
        addAGame(app)
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 10))
        let tls = app.switches["Secure connection (TLS)"]
        XCTAssertEqual(tls.value as? String, "0", "a new game starts with TLS off")
        let warning = app.staticTexts["Sent to the game unencrypted, as Secure connection (TLS) is off."]
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        tls.switches.firstMatch.tap()
        XCTAssertTrue(warning.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testTheEditorClosesTheOpenGameSoItCanBeDeleted() throws {
        let app = launch(["-uiTestScreen", "profileEditor"])
        XCTAssertTrue(app.textFields["Address"].waitForExistence(timeout: 30))
        // At the form's foot, whose rows are made as they come into view
        let delete = app.buttons["Delete"]
        scrollTo(delete, in: app)
        let close = app.buttons["Close game"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertFalse(delete.isEnabled)
        screenshot(app, named: "profile-editor-open-game")
        for row in Self.openProfileEditorsLowRows {
            let shown = element(row, in: app)
            scrollEitherWay(to: shown, in: app)
            XCTAssertLessThan(shown.frame.height, row.grown, "\(row.label), before it grows")
        }
        scrollTo(delete, in: app)
        try audit(
            app, growing: Self.profileEditorsLowRows + Self.openProfileEditorsLowRows,
            misread: [Self.misreadOpenGameNote])
        scrollEitherWay(to: close, in: app)
        close.tap()
        // The fake game is connected, so its close asks first: an action sheet on an iPhone, a popover on an iPad
        let onSheet = app.sheets.firstMatch.waitForExistence(timeout: 5)
        let confirm = onSheet ? app.sheets.buttons["Close game"] : app.popovers.buttons["Close game"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        scrollEitherWay(to: delete, in: app)
        XCTAssertTrue(delete.isEnabled)
    }

    // What the audit is not asked of them (`growing`)
    @MainActor
    func testTheOpenGamesRowsInTheEditorGrowAtTheLargestTextSize() throws {
        let app = launch(Self.largestText + ["-uiTestScreen", "profileEditor"])
        XCTAssertTrue(app.textFields["Address"].waitForExistence(timeout: 30))
        for row in Self.openProfileEditorsLowRows {
            let shown = element(row, in: app)
            scrollEitherWay(to: shown, in: app)
            XCTAssertGreaterThan(shown.frame.height, row.grown, "\(row.label) grows")
            screenshot(app, named: "profile-editor-open-game-largest-text")
        }
        if UIDevice.current.userInterfaceIdiom == .phone {
            // Whole on its three lines of 50 points, where fewer would cut it (`misreadOpenGameNote`)
            let note = app.staticTexts[Self.misreadOpenGameNote.label].firstMatch
            scrollEitherWay(to: note, in: app)
            XCTAssertGreaterThan(note.frame.height, 120)
        }
    }
}
