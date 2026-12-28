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
        addAGame(app)
        let nameField = app.textFields["Name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        enter(name, in: nameField)
        // The port before the address, so moving on to the address commits it. A tap at the field's trailing end puts
        // the caret after what is there, left to right as this test runs, which deletes then clear: not Command-A,
        // which a field may not have taken focus for yet
        let portField = app.textFields["Port"]
        // Scrolled into view first, which a tap at a coordinate does not do: below the keyboard it would land on a key
        portField.tap()
        portField.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        let shown = portField.value as? String ?? ""
        portField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: shown.count) + port)
        waitForText(port, in: portField)
        enter("127.0.0.1", in: app.textFields["Address"])
        app.buttons["Save"].tap()

        let row = profileRow(app, name)
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 30))
        let banner = app.staticTexts.matching(identifier: "consoleLine")
            .matching(NSPredicate(format: "label CONTAINS 'Red bold'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 30))
        screenshot(app, named: "game-screen-real-engine")
        try audit(app)
    }

    // As after a crash with a game open: the notice of it came up as the restored game was to be shown, whose push iOS
    // dropped, and no game opened after it showed either.
    @MainActor
    func testTheRestoredGameShowsOnceTheCrashNoticeIsAnswered() throws {
        try restoreAGame(after: "front", notice: "Mudlet crashed", answer: "Not now")
    }

    @MainActor
    func testTheRestoredGameShowsAfterTheNotificationsAreExplainedToo() throws {
        try restoreAGame(after: "front", notice: "Mudlet crashed", answer: "Not now", explains: true)
    }

    @MainActor
    func testTheRestoredGameShowsAfterIOSStoppedMudlet() throws {
        try restoreAGame(after: "awayConnected", notice: "Mudlet was stopped", answer: "OK")
    }

    /// Opens a game and starts the app again as after a run recorded as `run`, whose notice it answers. Once a new
    /// install, as the engine waits longer before each restore within ten minutes, and gives up at the fourth
    @MainActor
    private func restoreAGame(after run: String, notice: String, answer: String, explains: Bool = false) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "an iPad has the game beside the list")
        let server = try FakeGameServer()
        defer { server.stop() }
        let app = launch(realEngine: true)
        addAGame(app)
        let nameField = app.textFields["Name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        enter("Restored", in: nameField)
        let port = app.textFields["Port"]
        port.tap()
        // At the end of the port, which a tap in the field's middle is not
        port.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        port.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + String(server.port))
        enter("127.0.0.1", in: app.textFields["Address"])
        app.buttons["Save"].tap()
        let row = profileRow(app, "Restored")
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        tapOnceStill(row)
        let games = app.navigationBars.buttons["My games"]
        XCTAssertTrue(games.waitForExistence(timeout: 60), "the game's screen")
        Thread.sleep(forTimeInterval: 3)

        app.launchArguments.removeLast(Self.reset.count)
        if explains, let at = app.launchArguments.firstIndex(of: Self.noNotificationsExplanation[0]) {
            app.launchArguments.removeSubrange(at..<at + Self.noNotificationsExplanation.count)
        }
        app.launchArguments += ["-keepUITestEngine", "YES", "-appRun", run, "-engineStoppedAnswered", "NO"]
        app.terminate()
        app.launch()
        let answered = app.alerts[notice].buttons[answer]
        XCTAssertTrue(answered.waitForExistence(timeout: 30))
        // The engine restores the game meanwhile
        Thread.sleep(forTimeInterval: 5)
        answered.tap()
        if explains {
            let notNow = app.alerts["Allow notifications?"].buttons["Not now"]
            XCTAssertTrue(notNow.waitForExistence(timeout: 10))
            notNow.tap()
        }
        guard !games.waitForExistence(timeout: 15) else { return }
        screenshot(app, named: "restored-behind-the-list")
        tapOnceStill(row)
        XCTFail("the list shows, and Play \(games.waitForExistence(timeout: 15) ? "shows the game" : "shows none")")
    }

    // The engine's own files keep the profiles, which a relaunch in the UI tests reads from the same folder
    @MainActor
    func testAGameAddedOnTheRealEngineIsThereAfterARestart() throws {
        let app = launch(realEngine: true)
        addAGame(app)
        let nameField = app.textFields["Name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        enter("Kept game", in: nameField)
        enter("127.0.0.1", in: app.textFields["Address"])
        app.buttons["Save"].tap()
        let row = profileRow(app, "Kept game")
        XCTAssertTrue(row.waitForExistence(timeout: 30))

        relaunchKeepingState(app)
        XCTAssertTrue(row.waitForExistence(timeout: 30), "the game added before the restart is gone")
    }
}
