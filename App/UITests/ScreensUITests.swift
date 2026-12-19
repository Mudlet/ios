import XCTest

// Each screen as UITestScreens opens it, over the fake engine with one game connected: as it is, at the largest text
// size, in double-length strings and right to left, each photographed and audited
final class ScreensUITests: UITestCase {
    @MainActor
    func testTheGameScreen() throws {
        try checkScreen(uiTestScreen: "game", ready: "Welcome to Fake MUD!")
    }

    @MainActor
    func testTheProfileEditor() throws {
        try checkScreen(uiTestScreen: "profileEditor", ready: "Address")
    }

    @MainActor
    func testANewProfile() throws {
        try checkScreen(uiTestScreen: "newProfile", ready: "Address")
    }

    @MainActor
    func testAListedGamesDetails() throws {
        try checkScreen(uiTestScreen: "listedGame", ready: "Close")
    }

    @MainActor
    func testTheMap() throws {
        try checkScreen(uiTestScreen: "map", ready: "Find a room")
    }
}
