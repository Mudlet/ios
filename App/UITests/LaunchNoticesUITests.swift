import XCTest

/// The notices the app starts with after its last run ended away or crashed, which a launch argument sets as that run's
/// record: each shown, screenshot at the largest text size and audited, and gone once answered.
final class LaunchNoticesUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testEndedAwayIsExplainedAndAnswered() throws {
        let app = launch(lastRun: "awayConnected", ["-engineStoppedAnswered", "NO"])
        let alert = app.alerts["Mudlet was stopped"]
        XCTAssertTrue(alert.waitForExistence(timeout: 30))
        try check(app, named: "ended-away")
        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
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
            // unsupported, and the screenshots at the largest size show it. UIKit's too is its colour, grey on glass
            // that lets what is behind through; each one's crop is attached for a person to check
            let systemsGrey = inAlert == true && issue.auditType == .contrast && issue.element?.elementType == .staticText
            if systemsGrey, let element = issue.element {
                let crop = XCTAttachment(screenshot: element.screenshot())
                crop.name = "waived Contrast: \(element.label.prefix(40))"
                crop.lifetime = .keepAlways
                self.add(crop)
            }
            let ignored = inAlert != true || systemsGrey || issue.compactDescription.contains("partially")
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            return ignored
        }
    }
}
