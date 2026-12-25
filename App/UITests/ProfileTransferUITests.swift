import XCTest

final class ProfileTransferUITests: UITestCase {
    /// Each way a screen is checked: as it is, then the largest text size, double-length strings and right to left
    static let variants = [
        ("", [String]()), ("-largest-text", largestText), ("-double-length", doubleLength),
        ("-right-to-left", rightToLeft),
    ]

    /// The element of type whose label begins with text, as double-length strings repeat a label after itself
    @MainActor
    private func element(_ query: XCUIElementQuery, _ text: String) -> XCUIElement {
        query.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    /// Adds the game "Test Game" and opens its editor
    @MainActor
    private func editNewGame(_ app: XCUIApplication) {
        addAGame(app)
        let name = app.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        enter("Test Game", in: name)
        enter("fake.example", in: app.textFields.element(boundBy: 1))
        element(app.buttons, "Save").tap()
        let row = profileRow(app, "Test Game")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 1)
        element(app.buttons, "Edit").tap()
    }

    // A test for each layout: the four in one take longer than the 15 minutes CI gives a test
    @MainActor
    func testTheEditorsCopyAndExportAndTheCopySheet() throws {
        try checkTheEditorsCopyAndExport("", [])
    }

    @MainActor
    func testTheEditorsCopyAndExportAndTheCopySheetAtTheLargestTextSize() throws {
        try checkTheEditorsCopyAndExport("-largest-text", Self.largestText)
    }

    @MainActor
    func testTheEditorsCopyAndExportAndTheCopySheetInDoubleLength() throws {
        try checkTheEditorsCopyAndExport("-double-length", Self.doubleLength)
    }

    @MainActor
    func testTheEditorsCopyAndExportAndTheCopySheetRightToLeft() throws {
        try checkTheEditorsCopyAndExport("-right-to-left", Self.rightToLeft)
    }

    @MainActor
    private func checkTheEditorsCopyAndExport(_ suffix: String, _ arguments: [String]) throws {
        let app = launch(arguments)
        XCTAssertTrue(app.startBar.waitForExistence(timeout: 10))
        let importing = element(app.buttons, "Import a profile")
        scrollTo(importing, in: app)
        XCTAssertTrue(importing.exists)
        editNewGame(app)

        let settingsOnly = element(app.buttons, "Copy settings only")
        scrollTo(settingsOnly, in: app)
        XCTAssertTrue(settingsOnly.isEnabled)
        let export = element(app.buttons, "Export to a file")
        scrollTo(export, in: app)
        XCTAssertTrue(export.isEnabled)
        screenshot(app, named: "profile-editor-transfer" + suffix)
        try audit(app, growing: Self.profileEditorsLowRows)

        // Not Copy settings only, which begins as it does
        let copy = app.buttons.matching(NSPredicate(format: "label IN {'Copy', 'Copy Copy'}")).firstMatch
        scrollEitherWay(to: copy, in: app)
        copy.tap()
        XCTAssertTrue(
            app.navigationBars.matching(NSPredicate(format: "identifier IN {'Copy', 'Copy Copy'}")).firstMatch
                .waitForExistence(timeout: 10))
        let copyName = app.textFields.firstMatch
        // Under what the sheet says, which fills the screen at the largest text size
        scrollTo(copyName, in: app)
        XCTAssertTrue(copyName.waitForExistence(timeout: 10))
        if suffix.isEmpty {
            XCTAssertEqual(copyName.value as? String, "Test Game1")
        }
        screenshot(app, named: "profile-copy-name" + suffix)
        try audit(app)
        element(app.buttons, "Cancel").tap()
        scrollEitherWay(to: export, in: app)
        XCTAssertTrue(export.waitForExistence(timeout: 10))
        if suffix == "-largest-text" {
            // What the audit is not asked of them (`growing`)
            for row in Self.profileEditorsLowRows {
                let shown = element(row, in: app)
                scrollEitherWay(to: shown, in: app)
                XCTAssertGreaterThan(shown.frame.height, row.grown, "\(row.label) grows")
            }
        }
    }

    // What the audit is not asked of them (`growing`). Each beside its height at the default size, as a note twice as
    // long is as high there as the usual one is once grown
    @MainActor
    func testTheEditorsCopyAndExportGrowAtTheLargestTextSizeInDoubleLength() {
        let usual = heightsOfTheEditorsLowRows("", [])
        let largest = heightsOfTheEditorsLowRows("-largest-text", Self.largestText)
        for (row, (before, grown)) in zip(Self.profileEditorsLowRows, zip(usual, largest)) {
            XCTAssertGreaterThan(before, 0, "\(row.label) shows")
            XCTAssertGreaterThan(grown, before * 1.3, "\(row.label) grows")
        }
    }

    @MainActor
    private func heightsOfTheEditorsLowRows(_ suffix: String, _ arguments: [String]) -> [CGFloat] {
        let app = launch(arguments + Self.doubleLength)
        defer { app.terminate() }
        editNewGame(app)
        return Self.profileEditorsLowRows.map { row in
            let shown = element(row, in: app)
            scrollTo(shown, in: app)
            XCTAssertTrue(shown.label.hasPrefix(row.label + " ") || row.kind == .note, "\(row.label) in double length")
            if row.kind != .heading {
                screenshot(app, named: "profile-editor-double-length" + suffix + "-" + row.label)
            }
            print("PROBE height \(suffix) \(row.label) \(shown.frame) '\(shown.label.prefix(60))'")
            return shown.frame.height
        }
    }

    @MainActor
    func testProbeAudits() throws {
        defer { Self.probePartially = false; Self.probeOldRule = false }
        Self.probePartially = true
        for (old, doubled) in [(true, true), (false, true), (true, false), (false, false)] {
            let app = launch(["-probeFrozen"] + (doubled ? Self.doubleLength : []))
            editNewGame(app)
            Self.probeOldRule = old
            for row in Self.profileEditorsLowRows { scrollTo(element(row, in: app), in: app) }
            for row in Self.profileEditorsLowRows where element(row, in: app).exists {
                print("PROBE at \(row.kind) \(row.label) \(element(row, in: app).frame) of \(app.frame)")
            }
            print("PROBE audit old=\(old) doubled=\(doubled)")
            try audit(app, growing: Self.profileEditorsLowRows)
            print("PROBE audit over")
            app.terminate()
        }
        XCTFail("PROBE over")
    }

    @MainActor
    func testProbeNothingGrows() {
        continueAfterFailure = true
        let usual = heightsOfTheEditorsLowRows("", ["-probeFrozen"])
        let largest = heightsOfTheEditorsLowRows("-largest-text", ["-probeFrozen"] + Self.largestText)
        for (row, (before, grown)) in zip(Self.profileEditorsLowRows, zip(usual, largest)) {
            print("PROBE frozen \(row.kind) \(row.label) \(before) \(grown)")
            XCTAssertGreaterThan(before, 0, "\(row.label) shows")
            XCTAssertGreaterThan(grown, before * 1.3, "\(row.label) grows")
        }
    }

    @MainActor
    func testTheCopySheetAnswersAHardwareKeyboard() throws {
        let app = launch()
        editNewGame(app)
        let copy = element(app.buttons, "Copy")
        scrollTo(copy, in: app)
        copy.tap()
        let sheet = app.navigationBars["Copy"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        // Escape is the sheet's Cancel, which leaves the editor under it
        app.pressKey(.escape)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))
        XCTAssertTrue(element(app.buttons, "Export to a file").waitForExistence(timeout: 10))
    }

    @MainActor
    func testALinkToAnUnknownAddressOpensANewGameFilledInFromItInEachLayout() throws {
        for (suffix, arguments) in Self.variants {
            let app = launch(arguments)
            app.open(try XCTUnwrap(URL(string: "telnet://fake.example:4000")))

            let check = element(app.staticTexts, "A link filled this in.")
            XCTAssertTrue(check.waitForExistence(timeout: 10))
            if suffix.isEmpty {
                XCTAssertEqual(app.textFields["Address"].value as? String, "fake.example")
                XCTAssertEqual(app.textFields["Name"].value as? String, "Fake")
            }
            screenshot(app, named: "game-link-new-profile" + suffix)
            try audit(app)
            app.terminate()
        }
    }

    @MainActor
    func testALinkThatIsNoGamesAddressOpensNothingInEachLayout() throws {
        for (suffix, arguments) in Self.variants {
            let app = launch(arguments)
            app.open(try XCTUnwrap(URL(string: "telnet://-not-a-host-")))

            let alert = app.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 10))
            XCTAssertTrue(element(alert.staticTexts, "Not a game's address").exists)
            screenshot(app, named: "game-link-refused" + suffix)
            try audit(app)
            alert.buttons.firstMatch.tap()
            app.terminate()
        }
    }

    @MainActor
    func testALinkToMudletsGameAsksBeforeItConnects() throws {
        let app = launch()
        app.open(try XCTUnwrap(URL(string: "telnet://avalon.mud.de")))

        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(element(alert.staticTexts, "Connect to a game").exists)
        screenshot(app, named: "game-link-question")
        try audit(app)
        alert.buttons["Cancel"].tap()
        XCTAssertFalse(alert.exists)
    }
}
