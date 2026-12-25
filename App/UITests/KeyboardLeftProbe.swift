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

    /// The switcher test that expects a hardware keyboard and asks for none
    @MainActor
    private func pick(_ name: String, _ arguments: [String]) {
        let app = launch(arguments)
        let games = ["Abandoned Realms", "Achaea"]
        for (i, game) in games.enumerated() {
            if i > 0 { backToList(app) }
            app.tapUncovered(listedGame(app, game))
            XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        }
        app.buttons.matching(NSPredicate(format: "label CONTAINS ', game '")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Open games"].waitForExistence(timeout: 10))
        app.collectionViews["gameSwitcher"].buttons.matching(
            NSPredicate(
                format: "label BEGINSWITH 'Abandoned Realms, Connected' AND NOT label CONTAINS ', game '")
        ).firstMatch.tap()
        XCTAssertTrue(app.buttons["Abandoned Realms, Connected, game 1 of 2"].waitForExistence(timeout: 10))
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: app.textFields["Command"])
        print("PROBE \(name) | focus \(XCTWaiter.wait(for: [focused], timeout: 6) == .completed), \(state(app))")
        app.terminate()
    }

    @MainActor
    func testFocus() {
        pick("start, left alone", Self.leave)
        pick("start, let go", [])
        for round in 1...3 {
            keep()
            pick("\(round) after lasting, left alone", Self.leave)
            keep()
            pick("\(round) after lasting, let go", [])
        }
        XCTFail("PROBE done")
    }
}
