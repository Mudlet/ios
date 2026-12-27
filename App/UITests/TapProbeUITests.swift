import XCTest

final class TapProbeUITests: UITestCase {
    @MainActor
    func testAFirstTapOpensTheGame() throws {
        let app = launch()
        let game = listedGame(app, "Abandoned Realms")
        app.tapUncovered(game)
        let welcome = app.staticTexts["Welcome to Fake MUD!"]
        if welcome.waitForExistence(timeout: 15) { return }
        screenshot(app, named: "lost")
        app.tapUncovered(game)
        let second = welcome.waitForExistence(timeout: 15)
        XCTFail("PROBE lost, a second tap \(second ? "opened it" : "did not")")
    }
}
