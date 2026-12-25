import XCTest

/// The lists whose rows are links to pages, on an iPad with a hardware keyboard: the arrows go from row to row, and
/// Return alone opens one (`opensOnReturn`)
final class LinkRowsUITests: UITestCase {
    @MainActor
    private func bars(_ app: XCUIApplication) -> [String] {
        app.navigationBars.allElementsBoundByIndex.map(\.identifier)
    }

    /// Goes down as many rows, which opens none, then opens the one there, comes back, and opens one again from there
    @MainActor
    private func check(_ screen: String, ready: String, down: Int = 3) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(["-uiTestScreen", screen] + Self.lastingKeyboard)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", ready)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        let start = bars(app)
        func opens() -> Bool {
            for _ in 0..<10 where bars(app) == start { Thread.sleep(forTimeInterval: 0.3) }
            return bars(app) != start
        }
        for step in 1...down {
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(bars(app), start, "\(screen), down \(step)")
        }
        screenshot(app, named: "links-\(screen)")
        app.pressKey(.return)
        XCTAssertTrue(opens(), "\(screen), Return opens the row")
        app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for _ in 0..<10 where bars(app) != start { Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertEqual(bars(app), start)
        app.pressKey(.downArrow)
        Thread.sleep(forTimeInterval: 1)
        screenshot(app, named: "links-\(screen)-after")
        XCTAssertEqual(bars(app), start, "\(screen), down after coming back")
        app.pressKey(.return)
        XCTAssertTrue(opens(), "\(screen), the focus is on a row after coming back")
    }

    @MainActor
    func testTheScriptLibrary() throws { try check("scripts", ready: "Triggers") }

    @MainActor
    func testOnePage() throws { try check("scriptsOnePage", ready: "Variables", down: 1) }

    @MainActor
    func testRecipes() throws { try check("scriptsRecipes", ready: "Combat") }

    @MainActor
    func testAnItemsPartsInRecipes() throws { try check("scriptsRecipesItem", ready: "When") }

    @MainActor
    func testHelpAndAbout() throws { try check("about", ready: "Report a problem", down: 1) }

    @MainActor
    func testThePackages() throws { try check("packages", ready: "Delete old profiles", down: 1) }
}
