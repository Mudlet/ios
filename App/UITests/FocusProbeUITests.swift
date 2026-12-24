import XCTest

/// A probe, never to be merged: which way of moving the focus out of the search field works
final class FocusProbeUITests: UITestCase {
    @MainActor
    private func report(_ app: XCUIApplication, _ what: String) {
        let has = NSPredicate(format: "hasFocus == 1")
        let found = app.descendants(matching: .any).matching(has).allElementsBoundByIndex.map {
            "\($0.elementType.rawValue):\($0.label.prefix(25))"
        }
        print("FOCUSPROBE \(what): \(found) keyboard \(app.keyboards.firstMatch.exists)")
        screenshot(app, named: "focus-probe " + what)
    }

    @MainActor
    private func typed(_ mode: String) {
        let app = launch(["-returnProbe", mode])
        XCTAssertTrue(app.navigationBars["Find a game"].waitForExistence(timeout: 10))
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("ac")
        app.pressKey(.return)
        Thread.sleep(forTimeInterval: 5)
        report(app, mode + " return")
        app.pressKey(.downArrow)
        Thread.sleep(forTimeInterval: 1)
        report(app, mode + " down")
        app.pressKey(.downArrow)
        Thread.sleep(forTimeInterval: 1)
        report(app, mode + " down twice")
        app.pressKey(.tab)
        Thread.sleep(forTimeInterval: 1)
        report(app, mode + " tab")
    }

    /// No key sent at all, then one
    @MainActor
    func test0Attached() {
        for mode in ["none", "attach"] {
            let app = launch(["-returnProbe", mode])
            Thread.sleep(forTimeInterval: 10)
            report(app, mode + " untouched")
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 10)
            report(app, mode + " after a key")
            app.searchFields.firstMatch.tap()
            Thread.sleep(forTimeInterval: 3)
            report(app, mode + " search tapped")
        }
    }

    @MainActor func testANow() { typed("now") }
    @MainActor func testBLoop() { typed("loop") }
    @MainActor func testCResign() { typed("resign") }
    @MainActor func testDLate() { typed("late") }
    @MainActor func testEKit() { typed("kit") }

    /// Return with nothing typed, and Escape then the arrows
    @MainActor
    func testFEmpty() {
        for mode in ["now", "loop"] {
            let app = launch(["-returnProbe", mode])
            XCTAssertTrue(app.navigationBars["Find a game"].waitForExistence(timeout: 10))
            app.pressKey(.tab)
            Thread.sleep(forTimeInterval: 1)
            report(app, mode + " empty tab")
            app.pressKey(.return)
            Thread.sleep(forTimeInterval: 5)
            report(app, mode + " empty return")
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 1)
            report(app, mode + " empty down")
        }
        let app = launch(["-returnProbe", "loop"])
        XCTAssertTrue(app.navigationBars["Find a game"].waitForExistence(timeout: 10))
        app.pressKey(.downArrow)
        Thread.sleep(forTimeInterval: 1)
        report(app, "fresh down")
        app.pressKey(.tab)
        app.pressKey(.escape)
        Thread.sleep(forTimeInterval: 1)
        report(app, "escape")
        for key in 1...3 {
            app.pressKey(.downArrow)
            Thread.sleep(forTimeInterval: 1)
            report(app, "escape down \(key)")
        }
    }
}
