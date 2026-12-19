import XCTest

/// The secure-port question and the toasts over the notices gallery (`-noticesGallery connection`): its engine refuses
/// Connect securely, which a toast says with the question still up, and takes No; a setting changed there says it waits
/// for the next connection.
final class ConnectionNoticesUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testASecureOfferRefusedThenDeclined() throws {
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let alert = app.alerts["Secure connection available"]
        XCTAssertTrue(alert.waitForExistence(timeout: 30))
        try check(app, named: "secure-offer", within: alert)
        alert.buttons["Connect securely"].tap()
        let toast = app.descendants(matching: .any)["toast"].firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Not answered: the game is not connected"].exists)
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        alert.buttons["No, don't ask again"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
        try check(app, named: "secure-offer-refused-toast", within: toast)
        toast.buttons["Close"].tap()
        XCTAssertTrue(toast.waitForNonExistence(timeout: 10))
    }

    @MainActor
    func testNotNowPutsTheOfferOff() throws {
        let app = launch()
        let alert = app.alerts["Secure connection available"]
        XCTAssertTrue(alert.waitForExistence(timeout: 30))
        alert.buttons["Not now"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
        XCTAssertFalse(alert.waitForExistence(timeout: 3))
    }

    @MainActor
    func testASettingWaitingForTheNextConnectionIsSaid() throws {
        let app = launch([
            "-NSDoubleLocalizedStrings", "YES", "-AppleTextDirection", "YES",
            "-NSForceRightToLeftWritingDirection", "YES",
        ])
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 30))
        alert.buttons.element(boundBy: alert.buttons.count - 1).tap()
        app.buttons["Change a setting"].tap()
        let toast = app.descendants(matching: .any)["toast"].firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 10))
        try check(app, named: "next-connection-double-length-right-to-left", within: toast)
    }

    @MainActor
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-noticesGallery", "connection"] + arguments + ["-resetForUITests", "YES"]
        app.launch()
        return app
    }

    /// A screenshot, and the audit of what lies within element alone: the gallery around it is no screen of the app's.
    /// An alert's text is UIKit's, which caps its size: text that grows but not without limit is "partially"
    /// unsupported, and the screenshots at the largest size show it.
    @MainActor
    private func check(_ app: XCUIApplication, named name: String, within element: XCUIElement) throws {
        sleep(1)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let frame = element.frame
        try app.performAccessibilityAudit { issue in
            let inside = issue.element.map { frame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            let ignored = inside != true || issue.compactDescription.contains("partially")
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            return ignored
        }
    }
}
