import XCTest

/// Probe: what the arrows and Return do in lists whose rows are links to other pages
final class LinksWalkUITests: UITestCase {
    @MainActor
    private func walk(_ screen: String, _ arguments: [String] = [], steps: Int = 5) {
        let app = launch(["-uiTestScreen", screen] + Self.lastingKeyboard + arguments)
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        func say(_ key: String) {
            let bars = app.navigationBars.allElementsBoundByIndex.map(\.identifier)
            let ids = app.windows.allElementsBoundByIndex.map(\.identifier).filter { $0.contains("follows") }
            print("PROBE \(screen) \(arguments) \(key) \(bars) \(ids)")
            screenshot(app, named: "walk-\(screen)\(arguments.joined())-\(key)")
        }
        say("0")
        for step in 1...steps {
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 1)
            say("down\(step)")
        }
        app.pressKey(.return)
        Thread.sleep(forTimeInterval: 1)
        say("return")
        let back = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        if back.exists {
            back.tap()
            Thread.sleep(forTimeInterval: 1)
            say("back")
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 1)
            say("down-after")
        }
    }

    @MainActor
    func testOthers() {
        continueAfterFailure = true
        for screen in ["about", "changelog", "packages", "errorConsole", "scriptsRecipesItem"] {
            walk(screen, steps: 3)
        }
        XCTFail("PROBE is over")
    }

    @MainActor
    func testScripts() {
        continueAfterFailure = true
        for screen in ["scripts", "scriptsOnePage", "scriptsRecipes"] { walk(screen, ["-arrowsOnlyMove"]) }
        walk("scripts")
        XCTFail("PROBE is over")
    }
}
