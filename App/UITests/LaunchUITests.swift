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
        // The navigation bar's text size is UIKit's, which caps it
        let bars = app.navigationBars.allElementsBoundByIndex.map(\.frame)
        try app.performAccessibilityAudit { issue in
            guard issue.auditType == .dynamicType, let element = issue.element else { return false }
            return bars.contains { $0.contains(element.frame) }
        }
    }
}
