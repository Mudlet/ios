import XCTest

/// A probe, never to be merged: whether the library's foot comes down once Back closes a page with the keyboard up
final class FootProbe: UITestCase {
    @MainActor
    private func look(_ design: String, applies: Bool) {
        let app = launch(["-uiTestScreen", design, "-toastStays", "YES"])
        let lua = app.textViews["Lua"]
        XCTAssertTrue(lua.waitForExistence(timeout: 30))
        lua.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        if applies {
            lua.typeText(" ")
            app.buttons["Apply"].tap()
            XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        }
        app.navigationBars.buttons["Scripts"].tap()
        let start = Date()
        for turn in 0..<6 {
            let foot = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Aliases'")).firstMatch
            print(
                String(format: "FOOT %.2f", Date().timeIntervalSince(start)), design, applies,
                "keyboard", app.keyboards.firstMatch.exists, "aliases", foot.exists ? "\(foot.frame)" : "none",
                "undo", app.buttons["Undo"].exists ? "\(app.buttons["Undo"].frame)" : "none")
            screenshot(app, named: "foot-\(design)-\(applies)-\(turn)")
            Thread.sleep(forTimeInterval: turn < 3 ? 0.3 : 2)
        }
        XCTFail("a probe, failed to keep its log")
    }

    @MainActor func testApplied() { look("scriptsWorkbenchItem", applies: true) }
    @MainActor func testUntouched() { look("scriptsWorkbenchItem", applies: false) }
}
