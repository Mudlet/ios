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
        // The port before the address, so moving on to the address commits it. A tap at the field's trailing end puts
        // the caret after what is there, left to right as this test runs, which deletes then clear: not Command-A,
        // which a field may not have taken focus for yet
        let portField = app.textFields["Port"]
        // Scrolled into view first, which a tap at a coordinate does not do: below the keyboard it would land on a key
        portField.tap()
        portField.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        let shown = portField.value as? String ?? ""
        portField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: shown.count) + port)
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

    // The engine's own files keep the profiles, which a relaunch in the UI tests reads from the same folder
    @MainActor
    func testAGameAddedOnTheRealEngineIsThereAfterARestart() throws {
        let app = launch(realEngine: true)
        app.buttons["Add a game"].tap()
        let nameField = app.textFields["Name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        nameField.tap()
        nameField.typeText("Kept game")
        app.textFields["Address"].tap()
        app.textFields["Address"].typeText("127.0.0.1")
        app.buttons["Save"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Kept game, 127.0.0.1")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))

        relaunchKeepingState(app)
        XCTAssertTrue(row.waitForExistence(timeout: 30), "the game added before the restart is gone")
    }
}
