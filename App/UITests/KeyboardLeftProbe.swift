import XCTest

/// Never to be merged: whether the hardware keyboard `-keepHardwareKeyboard` attached outlives its app
final class ZKeyboardLeftProbe: UITestCase {
    static let leave = ["-probeLeaveKeyboard", "YES"]

    @MainActor
    private func open(_ arguments: [String]) -> XCUIApplication {
        let app = launch(arguments)
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func state(_ app: XCUIApplication) -> String {
        Thread.sleep(forTimeInterval: 2)
        let keyboard = app.keyboards.firstMatch
        let window = app.windows.firstMatch.frame
        let place = keyboard.exists ? "\(Int(keyboard.frame.minY)) of \(Int(window.height))" : "none"
        return "keyboard \(place), button \(app.buttons["Hide the keyboard"].exists)"
    }

    @MainActor
    private func line(_ app: XCUIApplication) -> XCUIElement {
        app.textFields["Command"].exists ? app.textFields["Command"] : app.secureTextFields["Password"]
    }

    @MainActor
    private func look(_ name: String, _ arguments: [String]) {
        let app = open(arguments + ["-ignoreHardwareKeyboard", "YES"])
        line(app).tap()
        print("PROBE \(name) | tapped: \(state(app))")
        line(app).typeText("Ann\n")
        XCTAssertTrue(app.secureTextFields["Password"].waitForExistence(timeout: 10))
        print("PROBE \(name) | name typed: \(state(app))")
        line(app).tap()
        line(app).typeText("secret\n")
        XCTAssertTrue(app.textFields["Command"].waitForExistence(timeout: 10))
        line(app).tap()
        print("PROBE \(name) | password sent: \(state(app))")
        app.terminate()
    }

    @MainActor
    private func keep() {
        let app = open(Self.lastingKeyboard)
        line(app).tap()
        print("PROBE lasting | tapped: \(state(app))")
        app.terminate()
    }

    @MainActor
    func testLeft() {
        look("start, let go", [])
        look("none before, left alone", Self.leave)
        for round in 1...4 {
            keep()
            look("\(round) after lasting, left alone", Self.leave)
            keep()
            look("\(round) after lasting, let go", [])
        }
        XCTFail("PROBE done")
    }
}
