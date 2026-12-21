import XCTest

// Probe, not for main: what Command-E reaches on the game screen, at three moments
final class KeyProbeUITests: UITestCase {
    @MainActor
    private func probe(_ app: XCUIApplication, _ moment: String) {
        let label = app.staticTexts["keyProbe"]
        let triggers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Triggers")).firstMatch
        let opened = triggers.waitForExistence(timeout: 5)
        print("PROBE \(moment): library \(opened ? "opened" : "not opened"); log: \(label.exists ? label.label : "none")")
        if opened {
            app.typeKey(.escape, modifierFlags: [])
            let closed = triggers.waitForNonExistence(timeout: 5)
            print("PROBE \(moment): Escape \(closed ? "closed it" : "left it open")")
            if !closed {
                app.buttons["Done"].firstMatch.tap()
                _ = triggers.waitForNonExistence(timeout: 5)
            }
        }
    }

    @MainActor
    func testWhatCommandEReaches() throws {
        let app = launch(["-uiTestScreen", "game"])
        let scripts = app.buttons["Scripts of Fake"]
        XCTAssertTrue(scripts.waitForExistence(timeout: 30))
        let field = app.textFields["Command"]
        print("PROBE start: field focused \(field.exists ? String(describing: field.value(forKey: "hasKeyboardFocus")) : "no field")")
        app.typeKey("e", modifierFlags: .command)
        probe(app, "at once")
        sleep(4)
        print("PROBE later: field focused \(field.exists ? String(describing: field.value(forKey: "hasKeyboardFocus")) : "no field")")
        app.typeKey("e", modifierFlags: .command)
        probe(app, "4 s later")
        if field.exists {
            field.tap()
            field.typeText("x")
            print("PROBE typed: field focused \(String(describing: field.value(forKey: "hasKeyboardFocus")))")
            app.typeKey("e", modifierFlags: .command)
            probe(app, "input line focused")
        }
    }
}
