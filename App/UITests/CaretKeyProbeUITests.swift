import XCTest

/// A probe, never to merge: what has the keys under a sheet opened over the caret on an iPhone, and what lets Esc close it
final class CaretKeyProbeUITests: UITestCase {
    @MainActor
    func testEscapeOverTheCaret() {
        continueAfterFailure = true
        for (from, way) in [("nothing", 0), ("line", 0), ("caret", 5), ("caret", 0), ("caret", 1), ("caret", 2), ("caret", 3), ("caret", 4)] {
            let app = launch(["-uiTestScreen", "gameCaretTab", "-caretProbe", "\(way)"] + Self.lastingKeyboard)
            let field = app.textFields["Command"]
            guard field.waitForExistence(timeout: 60) else { continue }
            if from != "nothing" { field.tap() }
            if from == "caret" { app.pressKey(.tab) }
            Thread.sleep(forTimeInterval: 2)
            let state = app.staticTexts["caretProbe"]
            var seen = "before [\(state.label)]"
            app.buttons["Game"].tap()
            Thread.sleep(forTimeInterval: 1)
            seen += "; menu [\(state.label)]"
            app.buttons["gameMenuAbout"].tap()
            let help = app.navigationBars["Help and about"]
            let up = help.waitForExistence(timeout: 20)
            Thread.sleep(forTimeInterval: 2)
            seen += "; up \(up) [\(state.label)]"
            app.pressKey(.escape)
            let closed = help.waitForNonExistence(timeout: 10)
            seen += "; Escape closes it \(closed) [\(state.label)]"
            if !closed {
                app.pressKey(.escape)
                seen += "; a second one \(help.waitForNonExistence(timeout: 10))"
            }
            Thread.sleep(forTimeInterval: 2)
            app.pressKey("x")
            Thread.sleep(forTimeInterval: 2)
            seen += "; then x gives '\(field.exists ? "\(field.value ?? "")" : "no field")' [\(state.label)]"
            XCTFail("ESCAPE from \(from) way \(way): \(seen)")
        }
    }
}
