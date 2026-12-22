import XCTest

/// That a changed setting waits for the next connection, over the notices gallery (`-noticesGallery connection`): said
/// in a toast, which Close takes away, and which goes by itself unless it stays for VoiceOver.
final class ConnectionNoticesUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testASettingWaitingForTheNextConnectionIsSaid() throws {
        // Staying, so that it does not go while the audit runs
        let app = launch([
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-toastStays", "YES",
        ])
        let toast = showToast(app)
        XCTAssertTrue(app.staticTexts["This takes effect the next time you connect."].exists)
        try check(app, named: "next-connection", within: toast)
    }

    @MainActor
    func testCloseTakesItAway() throws {
        // Staying, so that only Close can take it: by itself it goes in 8 seconds, and CI's simulator has taken 35 to
        // the tap
        let toast = showToast(launch(["-toastStays", "YES"]))
        toast.buttons["Close"].tap()
        XCTAssertTrue(toast.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testForVoiceOverItStaysUntilClose() throws {
        let toast = showToast(launch(["-toastStays", "YES"]))
        XCTAssertFalse(toast.waitForNonExistence(timeout: 12))
        toast.buttons["Close"].tap()
        XCTAssertTrue(toast.waitForNonExistence(timeout: 2))
    }

    @MainActor
    func testTheToastGoesByItself() throws {
        let toast = showToast(launch())
        XCTAssertTrue(toast.exists)
        XCTAssertTrue(toast.waitForNonExistence(timeout: 15))
    }

    @MainActor
    func testItInDoubleLengthStringsAndRightToLeft() throws {
        let app = launch([
            "-NSDoubleLocalizedStrings", "YES", "-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection",
            "YES", "-toastStays", "YES",
        ])
        try check(app, named: "next-connection-double-length-right-to-left", within: showToast(app))
    }

    @MainActor
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-noticesGallery", "connection"] + arguments + ["-resetForUITests", "YES"]
        app.launch()
        return app
    }

    @MainActor
    private func showToast(_ app: XCUIApplication) -> XCUIElement {
        let change = app.buttons["Change a setting"]
        XCTAssertTrue(change.waitForExistence(timeout: 30))
        change.tap()
        let toast = app.descendants(matching: .any)["toast"].firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 10))
        return toast
    }

    /// A screenshot, and the audit of what lies within element alone: the gallery around it is no screen of the app's
    @MainActor
    private func check(_ app: XCUIApplication, named name: String, within element: XCUIElement) throws {
        sleep(1)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let frame = element.frame
        try app.performAccessibilityAuditByType { issue in
            let inside = issue.element.map { frame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            // Text that grows but not without limit is "partially" unsupported, as the first screen's tests leave it;
            // the screenshots at the largest size show it
            let ignored = inside != true || issue.compactDescription.contains("partially")
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            return ignored
        }
    }
}
