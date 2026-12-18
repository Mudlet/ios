import XCTest

final class LaunchUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFirstScreen() throws {
        try checkFirstScreen(named: "first-screen")
    }

    @MainActor
    func testFirstScreenAtTheLargestTextSize() throws {
        try checkFirstScreen(
            named: "first-screen-largest-text",
            arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    }

    @MainActor
    func testFirstScreenInDoubleLengthStrings() throws {
        try checkFirstScreen(named: "first-screen-double-length", arguments: ["-NSDoubleLocalizedStrings", "YES"])
    }

    @MainActor
    func testFirstScreenRightToLeft() throws {
        try checkFirstScreen(
            named: "first-screen-right-to-left",
            arguments: ["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"])
    }

    @MainActor
    private func checkFirstScreen(named name: String, arguments: [String] = []) throws {
        let app = XCUIApplication()
        app.launchArguments += arguments
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        try app.performAccessibilityAudit()
    }
}
