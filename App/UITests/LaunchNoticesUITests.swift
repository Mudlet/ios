import XCTest

/// The notices the app starts with after its last run ended away or crashed, which a launch argument sets as that run's
/// record: each shown, screenshot at the largest text size and audited, and gone once answered.
final class LaunchNoticesUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testEndedAwayIsExplainedAndAnswered() throws {
        for largest in [true, false] {
            let app = launch(lastRun: "awayConnected", ["-engineStoppedAnswered", "NO"], largest: largest)
            let alert = app.alerts["Mudlet was stopped"]
            XCTAssertTrue(alert.waitForExistence(timeout: 30))
            try check(app, named: largest ? "ended-away" : "ended-away-default-size")
            alert.buttons["OK"].tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
        }
    }

    @MainActor
    func testEndedAwayWithNoGamesConnectedSaysNothing() throws {
        let app = launch(lastRun: "away", ["-engineStoppedAnswered", "NO"])
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 3))
    }

    @MainActor
    func testACrashIsOfferedForAReport() throws {
        let app = launch(lastRun: "front")
        let alert = app.alerts["Mudlet crashed"]
        XCTAssertTrue(alert.waitForExistence(timeout: 30))
        XCTAssertTrue(alert.buttons["Report"].exists)
        try check(app, named: "crash-offer")
        alert.buttons["Not now"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
    }

    @MainActor
    func testReportOpensReportAProblem() throws {
        let report = reportFromTheCrashOffer()
        report.buttons["Close"].tap()
        XCTAssertTrue(report.waitForNonExistence(timeout: 10))
        XCTAssertTrue(XCUIApplication().alerts["Allow notifications?"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testTheNotificationsAreExplainedOnceTheCrashOfferIsAnswered() throws {
        let app = launch(lastRun: "front", largest: false, explains: true)
        let alert = app.alerts["Mudlet crashed"]
        XCTAssertTrue(alert.waitForExistence(timeout: 30))
        alert.buttons["Not now"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.alerts["Allow notifications?"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testReportAProblemFromTheCrashOfferGoesWithASwipe() throws {
        let report = reportFromTheCrashOffer()
        report.swipeDown(velocity: .fast)
        XCTAssertTrue(report.waitForNonExistence(timeout: 10))
        // Not shown again: the swipe answered it as Close does
        XCTAssertFalse(report.waitForExistence(timeout: 3))
    }

    @MainActor
    func testACrashOfferInDoubleLengthStringsAndRightToLeft() throws {
        let app = launch(
            lastRun: "front",
            [
                "-NSDoubleLocalizedStrings", "YES", "-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection",
                "YES",
            ],
            largest: false)
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 30))
        try check(app, named: "crash-offer-double-length-right-to-left")
    }

    /// The app as after a last run recorded as `lastRun` (`AppRuns`' record), at the largest text size by default, the
    /// notifications' explanation held back unless `explains`
    @MainActor
    private func launch(
        lastRun: String, _ arguments: [String] = [], largest: Bool = true, explains: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-appRun", lastRun] + arguments + UITestCase.fakeEngine
        if !explains { app.launchArguments += UITestCase.noNotificationsExplanation }
        if largest {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        return app
    }

    /// Report a problem's bar, once the crash's offer was answered with Report. The notifications' explanation is due
    /// too, as for a player who has not answered it: the two asked for at once, SwiftUI showed neither
    @MainActor
    private func reportFromTheCrashOffer() -> XCUIElement {
        let app = launch(lastRun: "front", largest: false, explains: true)
        let alert = app.alerts["Mudlet crashed"]
        XCTAssertTrue(alert.waitForExistence(timeout: 30))
        alert.buttons["Report"].tap()
        let report = app.navigationBars["Report a problem"]
        XCTAssertTrue(report.waitForExistence(timeout: 10))
        return report
    }

    /// Whether the finding is the contrast of one of the two notices' messages at the largest text size, where the alert
    /// is too small for it and scrolls it: the audit measures the part past the alert's edge against what lies there.
    /// UIKit draws the message, at about 5 to 1 in run 50879187557 (the crash offer's) and 4.6 to 1, or 3.7 where the
    /// list behind shows through, in run 51049543860 (the other's); text of that size needs 3. Its crop is attached, for
    /// a person to check, and each is audited at the default size too, where the alert holds it whole
    @MainActor
    private func isScrolledMessage(_ issue: XCUIAccessibilityAuditIssue, of alert: XCUIElement) -> Bool {
        guard issue.auditType == .contrast, let element = issue.element,
            ["Mudlet stopped unexpectedly", "iOS stopped Mudlet while"].contains(where: element.label.hasPrefix),
            element.frame.height > alert.frame.height
        else { return false }
        let crop = XCTAttachment(screenshot: alert.screenshot())
        crop.name = "waived Contrast: \(element.label)"
        crop.lifetime = .keepAlways
        add(crop)
        return true
    }

    @MainActor
    private func check(_ app: XCUIApplication, named name: String) throws {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        // The alert alone: the first screen behind it has tests of its own
        try app.performAccessibilityAuditByType { issue in
            let inAlert = issue.element.map { element in
                app.alerts.firstMatch.frame.contains(CGPoint(x: element.frame.midX, y: element.frame.midY))
            }
            // An alert's text is UIKit's, which caps its size: text that grows but not without limit is "partially"
            // unsupported, and the screenshots at the largest size show it
            let ignored =
                inAlert != true || issue.compactDescription.contains("partially")
                || self.isScrolledMessage(issue, of: app.alerts.firstMatch)
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            return ignored
        }
    }
}
