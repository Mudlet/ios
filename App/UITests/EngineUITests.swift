import MudletCoreTesting
import XCTest

/// The app on the real engine, connected to the fake game (MudletCoreTesting's FakeGameServer): on the simulator, the
/// one the Mac started, as `App/Scripts/ci-test.sh` does.
final class EngineUITests: UITestCase {
    @MainActor
    func testAGameAddedOnTheRealEngineShowsItsColouredBanner() throws {
        let server = try FakeGameServer()
        defer { server.stop() }
        let port = String(server.port)
        let name = "Fake game"
        let app = launch(realEngine: true)
        app.buttons["Add a game"].tap()
        let nameField = app.textFields["Name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        nameField.tap()
        nameField.typeText(name)
        // The port before the address, so moving on to the address commits it. What is there is selected whole and
        // typed over: where a tap leaves the caret depends on which way the layout runs
        let portField = app.textFields["Port"]
        portField.tap()
        portField.typeKey("a", modifierFlags: .command)
        portField.typeText(port)
        XCTAssertEqual(portField.value as? String, port)
        app.textFields["Address"].tap()
        app.textFields["Address"].typeText("127.0.0.1")
        app.buttons["Save"].tap()

        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(name), 127.0.0.1, port \(port)"))
            .firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 30))
        let banner = app.staticTexts.matching(identifier: "consoleLine")
            .matching(NSPredicate(format: "label CONTAINS 'Red bold'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 30))
        screenshot(app, named: "game-screen-real-engine")
        try audit(app)
    }
}
