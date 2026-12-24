import XCTest

/// A probe, never to be merged: which way of making the start screen's rows lets the keyboard's focus onto them
final class FocusProbeUITests: UITestCase {
    @MainActor
    private func report(_ app: XCUIApplication, _ what: String) {
        let found = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == 1"))
            .allElementsBoundByIndex.map {
                "\($0.elementType.rawValue):\($0.label.prefix(20)):"
                    + "\($0.descendants(matching: .button).firstMatch.exists ? $0.descendants(matching: .button).firstMatch.label.prefix(20) : "-")"
                    + " \(Int($0.frame.minY))"
            }
        print("FOCUSPROBE \(what): \(found) bar \(app.navigationBars.allElementsBoundByIndex.map(\.identifier))")
        screenshot(app, named: "focus-probe " + what)
    }

    @MainActor
    private func press(_ app: XCUIApplication, _ key: XCUIKeyboardKey, _ what: String) {
        app.pressKey(key)
        Thread.sleep(forTimeInterval: 1)
        report(app, what)
    }

    @MainActor
    private func walk(_ mode: String) {
        var app = launch(["-returnProbe", mode])
        XCTAssertTrue(app.navigationBars["Find a game"].waitForExistence(timeout: 10))
        for turn in 1...4 { press(app, .downArrow, "\(mode) down \(turn)") }
        for turn in 1...4 { press(app, .upArrow, "\(mode) up \(turn)") }
        press(app, .tab, "\(mode) tab")
        press(app, .downArrow, "\(mode) tab down")
        app = launch(["-returnProbe", mode])
        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText("ac")
        Thread.sleep(forTimeInterval: 2)
        report(app, "\(mode) typed")
        press(app, .downArrow, "\(mode) typed down")
        press(app, .downArrow, "\(mode) typed down twice")
        press(app, .upArrow, "\(mode) typed up")
        press(app, .return, "\(mode) typed return")
        app = launch(["-returnProbe", mode])
        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText("ac")
        press(app, .return, "\(mode) return in the field")
        press(app, .downArrow, "\(mode) return in the field, down")
    }

    @MainActor func testA() { walk("keep") }
    @MainActor func testB() { walk("keepRowAuto") }
    @MainActor func testC() { walk("keepRowFocusable") }
    @MainActor func testD() { walk("keepRowEdit") }
}
