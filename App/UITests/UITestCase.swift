import XCTest

/// A UI test that starts the app as a new install, and checks a screen in the largest text size, double-length
/// strings and right to left, each with an accessibility audit and a screenshot.
class UITestCase: XCTestCase {
    static let largestText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    static let doubleLength = ["-NSDoubleLocalizedStrings", "YES"]
    static let rightToLeft = ["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-resetForUITests"] + arguments
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        return app
    }

    @MainActor
    func screenshot(_ app: XCUIApplication, named name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    /// Launches with `arguments`, waits for `ready`, saves a screenshot named `name` and audits the screen.
    @MainActor
    func checkScreen(
        named name: String, arguments: [String] = [], ready: (XCUIApplication) -> XCUIElement
    ) throws {
        let app = launch(arguments)
        XCTAssertTrue(ready(app).waitForExistence(timeout: 30))
        screenshot(app, named: name)
        try app.performAccessibilityAudit()
    }
}
