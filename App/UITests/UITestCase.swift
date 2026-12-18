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

    /// After the other arguments, as each `-key` takes the argument after it as its value
    static let reset = ["-resetForUITests", "YES"]

    @MainActor
    func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += arguments + Self.reset
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        return app
    }

    /// Launches the app again with what the last run kept
    @MainActor
    func relaunchKeepingState(_ app: XCUIApplication) {
        app.terminate()
        app.launchArguments.removeLast(Self.reset.count)
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
    }

    /// Swipes the list up until the element is on screen, as a long list makes its rows only as they come into view
    @MainActor
    func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<20 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
    }

    /// The accessibility audit, less text a view cuts on purpose: the summaries of the listed games show their first
    /// lines only, and their whole description is a tap away
    @MainActor
    func audit(_ app: XCUIApplication) throws {
        try app.performAccessibilityAudit { issue in
            issue.auditType == .textClipped && issue.element?.elementType == .button
        }
    }

    @MainActor
    func screenshot(_ app: XCUIApplication, named name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    /// Launches with `arguments`, waits for a button whose label begins with `ready`, saves a screenshot named `name`
    /// and audits the screen.
    @MainActor
    func checkScreen(named name: String, arguments: [String] = [], ready: String) throws {
        let app = launch(arguments)
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", ready)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        screenshot(app, named: name)
        try audit(app)
    }
}
