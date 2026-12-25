import XCTest

/// The lists whose rows are links to pages, on an iPad with a hardware keyboard: the arrows go from row to row, Return
/// alone opens one (`opensOnReturn`), and Command-[ comes back
final class LinkRowsUITests: UITestCase {
    @MainActor
    private func bars(_ app: XCUIApplication) -> [String] {
        app.navigationBars.allElementsBoundByIndex.map(\.identifier)
    }

    /// Whether the row with this text has the keyboard's focus, which a list's cell tells, unlike a button in it
    @MainActor
    private func focused(_ app: XCUIApplication, _ row: String) -> Bool {
        app.cells.matching(NSPredicate(format: "hasFocus == true"))
            .containing(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch.exists
    }

    /// Goes to the row, down and then up, as the first arrow may come in anywhere, which opens none on the way. Then opens
    /// it, comes back, and goes on
    @MainActor
    private func check(_ screen: String, row: String) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(["-uiTestScreen", screen] + Self.lastingKeyboard)
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
                .waitForExistence(timeout: 30))
        let start = bars(app)
        func becomes(_ done: () -> Bool) -> Bool {
            for _ in 0..<15 where !done() { Thread.sleep(forTimeInterval: 0.3) }
            return done()
        }
        for step in 0..<18 where !focused(app, row) {
            app.pressKey(step < 6 ? .downArrow : .upArrow)
            Thread.sleep(forTimeInterval: 0.7)
            XCTAssertEqual(bars(app), start, "\(screen), arrow \(step)")
        }
        XCTAssertTrue(focused(app, row), "\(screen), the arrows come to \(row)")
        screenshot(app, named: "links-\(screen)")
        app.pressKey(.return)
        XCTAssertTrue(becomes { bars(app) != start }, "\(screen), Return opens it")
        app.pressKey("[", modifierFlags: .command)
        XCTAssertTrue(becomes { bars(app) == start }, "\(screen), Command-[ comes back")
        // iPadOS leaves the focus on no row then, and the next arrows bring it back
        for step in 0..<3 {
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 0.7)
            XCTAssertEqual(bars(app), start, "\(screen), arrow \(step) after coming back")
        }
    }

    @MainActor
    func testTheScriptLibrary() throws { try check("scripts", row: "Aliases") }

    @MainActor
    func testOnePage() throws { try check("scriptsOnePage", row: "Error Console") }

    @MainActor
    func testRecipes() throws { try check("scriptsRecipes", row: "Combat") }

    // Beside the library, where the arrows go on from it
    @MainActor
    func testAnItemsPartsInRecipes() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(["-uiTestScreen", "scriptsRecipesItem"] + Self.lastingKeyboard)
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Then'")).firstMatch
                .waitForExistence(timeout: 30))
        let start = bars(app)
        for step in 0..<6 {
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 0.7)
            XCTAssertEqual(bars(app), start, "arrow \(step)")
        }
    }

    @MainActor
    func testHelpAndAbout() throws { try check("about", row: "Report a problem") }

    @MainActor
    func testThePackages() throws { try check("packages", row: "Delete old profiles") }
}
