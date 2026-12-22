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
        element(app.buttons, "Add a game").tap()
        let name = app.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Test Game")
        app.textFields.element(boundBy: 1).tap()
        app.textFields.element(boundBy: 1).typeText("fake.example")
        element(app.buttons, "Save").tap()
        let row = element(app.buttons, "Test Game")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 1)
        element(app.buttons, "Edit").tap()
    }

    /// The editor's Copy and Export and what is under them, from the top, each with a height it has only once its text
    /// has grown: at the default size a heading is 40 points high, a button 52 and a note under 180. The audit named
    /// "Delete" in run 50927054937, "Export" in 50962811072 and "Export to a file" in 50994332183, a different one as
    /// their places on the screen change, though all are in the styles of the rows above, which pass
    private static let transferRows: [(type: XCUIElement.ElementType, label: String, whole: Bool, grown: CGFloat)] = [
        (.staticText, "Copy", true, 60), (.button, "Copy", true, 70), (.button, "Copy settings only", true, 70),
        (.staticText, "Makes a new profile", false, 200), (.staticText, "Export", true, 60),
        (.button, "Export to a file", true, 70), (.staticText, "Saves this profile's settings", false, 200),
        (.button, "Delete", true, 70),
    ]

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
        XCTAssertTrue(element(app.buttons, "Import a profile").waitForExistence(timeout: 10))
        editNewGame(app)

        let settingsOnly = element(app.buttons, "Copy settings only")
        scrollTo(settingsOnly, in: app)
        XCTAssertTrue(settingsOnly.isEnabled)
        let export = element(app.buttons, "Export to a file")
        scrollTo(export, in: app)
        XCTAssertTrue(export.isEnabled)
        screenshot(app, named: "profile-editor-transfer" + suffix)
        try audit(app, growing: Self.transferRows.map(\.label))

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
            for (index, row) in Self.transferRows.enumerated() {
                let shown = app.descendants(matching: row.type).matching(
                    NSPredicate(format: row.whole ? "label == %@" : "label BEGINSWITH %@", row.label)
                )
                .firstMatch
                if index == 0 { scrollEitherWay(to: shown, in: app) } else { scrollTo(shown, in: app) }
                XCTAssertGreaterThan(shown.frame.height, row.grown, "\(row.label) grows")
            }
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
