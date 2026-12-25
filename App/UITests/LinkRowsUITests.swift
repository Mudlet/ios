import XCTest

/// The lists whose rows are links to pages, on an iPad with a hardware keyboard: the arrows go from row to row, Return
/// alone opens one (`opensOnReturn`), and Command-[ comes back to it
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

    /// Goes to the row, down and then up, as the first arrow may come in anywhere, and in a second column by the right
    /// arrow; that opens none on the way. Then opens it, and comes back to it
    @MainActor
    private func check(_ screen: String, row: String, beside: Bool = false) throws {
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
            app.pressKey(beside && step == 1 ? .rightArrow : step < 6 ? .downArrow : .upArrow)
            Thread.sleep(forTimeInterval: 0.7)
            XCTAssertEqual(bars(app), start, "\(screen), arrow \(step)")
        }
        XCTAssertTrue(focused(app, row), "\(screen), the arrows come to \(row)")
        screenshot(app, named: "links-\(screen)")
        app.pressKey(.return)
        XCTAssertTrue(becomes { bars(app) != start }, "\(screen), Return opens it")
        app.pressKey("[", modifierFlags: .command)
        XCTAssertTrue(becomes { bars(app) == start }, "\(screen), Command-[ comes back")
        XCTAssertTrue(becomes { focused(app, row) }, "\(screen), to \(row)")
        screenshot(app, named: "links-\(screen)-back")
    }

    @MainActor
    func testTheScriptLibrary() throws { try check("scripts", row: "Aliases") }

    @MainActor
    func testOnePage() throws { try check("scriptsOnePage", row: "Error Console") }

    @MainActor
    func testRecipes() throws { try check("scriptsRecipes", row: "Combat") }

    @MainActor
    func testAnItemsPartsInRecipes() throws { try check("scriptsRecipesItem", row: "Then", beside: true) }

    @MainActor
    func testHelpAndAbout() throws { try check("about", row: "Report a problem") }

    @MainActor
    func testThePackages() throws { try check("packages", row: "Delete old profiles") }
}
