import XCTest

/// A probe, never to merge: which of the caret's line's menu's buttons the arrows and Tab come to
final class CaretKeyProbeUITests: UITestCase {
    @MainActor
    func testMenuKeys() {
        continueAfterFailure = true
        for lasting in [false, true] {
            let app = launch(["-uiTestScreen", "gameCaretTab"] + (lasting ? Self.lastingKeyboard : []))
            let field = app.textFields["Command"]
            guard field.waitForExistence(timeout: 60) else { continue }
            field.tap()
            app.pressKey(.tab)
            Thread.sleep(forTimeInterval: 3)
            app.pressKey(.return)
            let names = ["Copy line", "Share…", "Make a trigger from this line", "Search the text"]
            let up = app.buttons[names[0]].waitForExistence(timeout: 20)
            var seen = "up \(up)"
            for (key, name) in [
                (XCUIKeyboardKey.downArrow, "down"), (.downArrow, "down"), (.tab, "tab"), (.tab, "tab"),
            ] {
                app.pressKey(key)
                let there = app.buttons[names[0]].exists
                seen += "; \(name) up \(there) " + names.filter { app.buttons[$0].hasFocus }.joined(separator: ",")
            }
            XCTContext.runActivity(named: "MENUKEYS lasting \(lasting): \(seen)") { _ in }
        }
    }

    /// Whether an alert that comes up over the caret, or over the line typed in, answers to the keyboard
    @MainActor
    func testAlertKeys() {
        continueAfterFailure = true
        for (lasting, caret) in [(false, true), (true, true), (true, false), (false, false)] {
            let app = launch(["-uiTestScreen", "gameCaretTabOffer"] + (lasting ? Self.lastingKeyboard : []))
            let field = app.textFields["Command"]
            guard field.waitForExistence(timeout: 60) else { continue }
            field.tap()
            Thread.sleep(forTimeInterval: 1)
            if caret { app.pressKey(.tab) }
            let alert = app.alerts.firstMatch
            var seen = "up \(alert.waitForExistence(timeout: 90))"
            Thread.sleep(forTimeInterval: 2)
            app.pressKey(.escape)
            seen += "; Escape closes it \(alert.waitForNonExistence(timeout: 10))"
            if alert.exists {
                app.pressKey(.return)
                seen += "; Return closes it \(alert.waitForNonExistence(timeout: 10))"
            }
            Thread.sleep(forTimeInterval: 2)
            app.pressKey("x")
            Thread.sleep(forTimeInterval: 2)
            seen += "; then x gives '\(field.value ?? "")'"
            XCTContext.runActivity(named: "ALERTKEYS lasting \(lasting) caret \(caret): \(seen)") { _ in }
        }
    }
}
