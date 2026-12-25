import XCTest

/// The lists whose rows are links to pages, on an iPad with a hardware keyboard: the arrows go from row to row, and
/// Return alone opens one (`opensOnReturn`)
final class LinkRowsUITests: UITestCase {
    @MainActor
    private func bars(_ app: XCUIApplication) -> [String] {
        app.navigationBars.allElementsBoundByIndex.map(\.identifier)
    }

    /// Goes down as many rows, which opens none, opens the one there, comes back and opens it again
    @MainActor
    private func check(_ screen: String, ready: String, down: Int) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(["-uiTestScreen", screen] + Self.lastingKeyboard)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", ready)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        let start = bars(app)
        func becomes(_ done: ([String]) -> Bool) -> Bool {
            for _ in 0..<15 where !done(bars(app)) { Thread.sleep(forTimeInterval: 0.3) }
            return done(bars(app))
        }
        for step in 1...down {
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(bars(app), start, "\(screen), down \(step)")
        }
        screenshot(app, named: "links-\(screen)")
        app.pressKey(.return)
        XCTAssertTrue(becomes { $0 != start }, "\(screen), Return opens the row")
        let page = bars(app)
        app.pressKey("[", modifierFlags: .command)
        XCTAssertTrue(becomes { $0 == start }, "\(screen), Command-[ goes back")
        Thread.sleep(forTimeInterval: 1)
        screenshot(app, named: "links-\(screen)-back")
        app.pressKey(.return)
        XCTAssertTrue(becomes { $0 == page }, "\(screen), the focus is on the same row after coming back")
    }

    @MainActor
    func testTheScriptLibrary() throws { try check("scripts", ready: "Triggers", down: 3) }

    @MainActor
    func testOnePage() throws { try check("scriptsOnePage", ready: "Variables", down: 1) }

    @MainActor
    func testRecipes() throws { try check("scriptsRecipes", ready: "Combat", down: 2) }

    @MainActor
    func testAnItemsPartsInRecipes() throws { try check("scriptsRecipesItem", ready: "When", down: 3) }

    @MainActor
    func testHelpAndAbout() throws { try check("about", ready: "Report a problem", down: 1) }

    @MainActor
    func testThePackages() throws { try check("packages", ready: "Delete old profiles", down: 1) }
}
