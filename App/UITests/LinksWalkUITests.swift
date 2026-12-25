import XCTest

/// Probe: what the down arrow alone does in lists whose rows are links to other pages
final class LinksWalkUITests: UITestCase {
    @MainActor
    private func walk(_ screen: String) throws {
        let app = launch(["-uiTestScreen", screen] + Self.lastingKeyboard)
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        func bars() -> [String] { app.navigationBars.allElementsBoundByIndex.map(\.identifier) }
        let start = bars()
        print("PROBE \(screen) 0 \(start)")
        screenshot(app, named: "walk-\(screen)-0")
        for step in 1...6 {
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 1)
            print("PROBE \(screen) \(step) \(bars())")
            screenshot(app, named: "walk-\(screen)-\(step)")
        }
    }

    @MainActor
    func testWalks() throws {
        continueAfterFailure = true
        for screen in ["scripts", "scriptsWorkbench", "scriptsOnePage", "scriptsRecipes"] { try walk(screen) }
        let app = launch(Self.lastingKeyboard)
        XCTAssertTrue(app.startBar.waitForExistence(timeout: 10))
        app.pressKey(",", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 3)
        for step in 0...6 {
            print("PROBE settings \(step) \(app.navigationBars.allElementsBoundByIndex.map(\.identifier))")
            screenshot(app, named: "walk-settings-\(step)")
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 1)
        }
        XCTFail("PROBE is over")
    }
}
