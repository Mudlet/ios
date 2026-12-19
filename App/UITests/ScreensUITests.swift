import XCTest

// Each screen as UITestScreens opens it, over the fake engine with one game connected: as it is, at the largest text
// size, in double-length strings and right to left, each photographed and audited
final class ScreensUITests: UITestCase {
    @MainActor
    func testHelpAndAbout() throws {
        try checkScreen(uiTestScreen: "about", ready: "Version")
    }

    @MainActor
    func testReportAProblem() throws {
        try checkScreen(uiTestScreen: "report", ready: "Ready to send")
    }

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
    func testTheChangelog() throws {
        try checkScreen(uiTestScreen: "changelog", ready: "No release notes yet")
    }

    @MainActor
    func testTheMap() throws {
        try checkScreen(uiTestScreen: "map", ready: "Find a room")
    }

    @MainActor
    func testTheMapDownloadedByItself() throws {
        try checkScreen(uiTestScreen: "mapAutoDownload", ready: "No map yet")
    }

    @MainActor
    func testTheScriptLibrary() throws {
        try checkScreen(uiTestScreen: "scripts", ready: "Scripts")
    }

    @MainActor
    func testTheVariables() throws {
        try checkScreen(uiTestScreen: "variables", ready: "Variables")
    }

    @MainActor
    func testTheErrorConsole() throws {
        try checkScreen(uiTestScreen: "errorConsole", ready: "Error Console")
    }

    @MainActor
    func testMakingATriggerFromALine() throws {
        try checkScreen(uiTestScreen: "triggerFromLine", ready: "Make a Trigger")
    }

    @MainActor
    func testThePackageManager() throws {
        try checkScreen(uiTestScreen: "packages", ready: "Delete old profiles")
    }

    @MainActor
    func testThePackageRepository() throws {
        try checkScreen(uiTestScreen: "packagesExplore", ready: "Enable accessibility")
    }

    @MainActor
    func testThePackageUpdates() throws {
        try checkScreen(uiTestScreen: "packagesUpdates", ready: "Generic Mapper")
    }

    @MainActor
    func testTheCommandHistory() throws {
        try checkScreen(uiTestScreen: "history", ready: "Command history")
    }

    @MainActor
    func testTheGameSwitcher() throws {
        try checkScreen(uiTestScreen: "switcher", ready: "Open games")
    }

    @MainActor
    func testARefusedCertificate() throws {
        try checkScreen(uiTestScreen: "certificate", ready: "Certificate not trusted")
    }

    @MainActor
    func testTheSelfTest() throws {
        try checkScreen(uiTestScreen: "selfTest", ready: "Self-test")
    }
}
