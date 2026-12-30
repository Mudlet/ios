import XCTest

// Probe only: the scrolled-far test several times in one run
final class CaretFarUITests: UITestCase {
    @MainActor
    func testFar1() { far() }

    @MainActor
    func testFar2() { far() }

    @MainActor
    func testFar3() { far() }

    @MainActor
    func testFar4() { far() }

    @MainActor
    private func far() {
        let app = launch(["-uiTestScreen", "gameCaretTabLong"] + Self.lastingKeyboard)
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        app.pressKey(.tab)
        waitForKeys(false, field, "the caret has the keys")
        app.pressKeyKeepingFocus(.upArrow, modifierFlags: .command)
        let first = app.staticTexts["Line 0 of a long game"]
        waitUntilInView(first)
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        for _ in 0..<3 { console.swipeUp(velocity: .fast) }
        XCTAssertFalse(first.exists && first.isHittable, "still in view")
        app.pressKeyKeepingFocus(.return, modifierFlags: [])
        let copy = app.buttons["Copy line"]
        XCTAssertTrue(copy.waitForExistence(timeout: 20), "the line's menu")
        app.pressKeyKeepingFocus(.escape, modifierFlags: [])
        XCTAssertTrue(copy.waitForNonExistence(timeout: 20), "the menu closed")
        waitUntilInView(first)
    }
}
