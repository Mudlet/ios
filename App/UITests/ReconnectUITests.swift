import XCTest

final class ReconnectUITests: UITestCase {
    /// A letter typed before and after a tap on Reconnect in the list over the game, whose line had the keyboard
    @MainActor
    func testALineKeepsTheKeyboardOverReconnect() throws {
        let app = launch(Self.lastingKeyboard)
        app.tapUncovered(listedGame(app, "Achaea"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        app.buttons["Game"].tap()
        app.buttons["Disconnect from Achaea"].tap()
        XCTAssertTrue(app.buttons["Connect to Achaea"].waitForExistence(timeout: 10))
        let line = app.textFields["Command"]
        line.tap()
        app.pressKey("a")
        app.pressKey("b")
        print("FOUND before: \(String(describing: line.value))")
        backToList(app)
        app.pressKey("c")
        let reconnect = app.buttons["Reconnect to Achaea"]
        reconnect.tap()
        XCTAssertTrue(app.buttons["Connect to Achaea"].waitForNonExistence(timeout: 10))
        app.pressKey("d")
        Thread.sleep(forTimeInterval: 1)
        screenshot(app, named: "reconnect-after")
        print("FOUND after: \(String(describing: line.value)) list still there \(reconnect.exists)")
    }
}
