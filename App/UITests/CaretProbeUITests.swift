import XCTest

/// A probe, never merged: each test fails with the app's own log of the caret and the focus
final class CaretProbeUITests: UITestCase {
    @MainActor
    private func probe(_ mode: String, press: @MainActor (XCUIApplication) -> Void) {
        let app = launch(["-uiTestScreen", "gameCaretTab", "-caretProbe", mode])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        press(app)
        Thread.sleep(forTimeInterval: 3)
        let log = app.staticTexts["caretProbe"]
        let afterCaret = log.label
        app.pressKey(.downArrow)
        Thread.sleep(forTimeInterval: 1)
        app.pressKey("l")
        Thread.sleep(forTimeInterval: 1)
        XCTFail(
            "PROBE \(mode): \(afterCaret) ||| THEN DOWN, L: \(log.label.dropFirst(afterCaret.count)) ||| field \(String(describing: field.value))"
        )
    }

    @MainActor func testNow() { probe("now") { $0.pressKey(.tab) } }
    @MainActor func testRetry() { probe("retry") { $0.pressKey(.tab) } }
    @MainActor func testResign() { probe("resign") { $0.pressKey(.tab) } }
    @MainActor func testResponder() { probe("responder") { $0.pressKey(.tab) } }
    /// XCTest's own Tab, after a key that attaches the keyboard
    @MainActor func testTypeKey() {
        probe("retry") {
            $0.typeKey(.F19, modifierFlags: .control)
            Thread.sleep(forTimeInterval: 0.5)
            $0.typeKey(.tab, modifierFlags: [])
        }
    }
    /// Option-Tab is the caret key too, and goes by `typeKey`
    @MainActor func testOptionTab() { probe("retry") { $0.pressKey(.tab, modifierFlags: .option) } }

    /// The list with no game open, as an upright iPad shows it
    @MainActor private func look(_ name: String, _ arguments: [String] = []) {
        let app = launch(arguments)
        Thread.sleep(forTimeInterval: 2)
        screenshot(app, named: "probe-list" + name)
        XCTFail(
            "PROBE list\(name): \(app.navigationBars.allElementsBoundByIndex.map { "\($0.identifier) \($0.frame) \($0.isHittable)" }) pick \(app.staticTexts["Pick a game to play it, or add one."].frame)"
        )
    }
    @MainActor func testLook() { look("") }
    @MainActor func testLookLargest() { look("-largest", Self.largestText) }
    @MainActor func testLookDouble() { look("-double", Self.doubleLength) }
}
