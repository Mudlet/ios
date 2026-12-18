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

    @MainActor
    func screenshot(_ app: XCUIApplication, named name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    /// The accessibility audit, less what the app does not decide: text a view cuts on purpose (the summaries of the
    /// listed games show their first lines only, their whole description a tap away), the contrast of a disabled
    /// control, which WCAG exempts, and the text size of the navigation bar, which UIKit caps. Each finding is logged
    /// with its element, as the audit's own message does not name it.
    @MainActor
    func audit(_ app: XCUIApplication) throws {
        let bar = app.navigationBars.firstMatch
        let barFrame = bar.exists ? bar.frame : .null
        try app.performAccessibilityAudit { issue in
            let element = issue.element
            let ignored =
                (issue.auditType == .textClipped && element?.elementType == .button)
                || (issue.auditType == .contrast && element?.isEnabled == false)
                || (issue.auditType == .dynamicType && element.map { barFrame.contains($0.frame) } == true)
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            return ignored
        }
    }

    /// Launches with `arguments`, waits for a button whose label begins with `ready`, saves a screenshot named `name`
    /// and audits the screen.
    @MainActor
    func checkScreen(named name: String, arguments: [String] = [], ready: String) throws {
        let app = launch(arguments)
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", ready)).firstMatch
        scrollTo(button, in: app)
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        screenshot(app, named: name)
        try audit(app)
    }
}
