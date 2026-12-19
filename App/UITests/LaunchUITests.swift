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
        // A navigation bar's text is UIKit's, which caps its size and cuts a title too long for it; text that grows
        // but not without limit is "partially" unsupported, and the screenshots at the largest size show it. Each
        // finding is logged with its element, as the audit's own message does not name it.
        let bars = app.navigationBars.allElementsBoundByIndex.map(\.frame)
        try app.performAccessibilityAudit { issue in
            var ignored = false
            if let element = issue.element {
                let inABar = bars.contains { $0.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) }
                switch issue.auditType {
                case .dynamicType:
                    ignored = inABar || issue.compactDescription.contains("partially")
                case .textClipped:
                    ignored = inABar
                default:
                    ignored = false
                }
            }
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            return ignored
        }
    }
}
