import XCTest

/// A feature callout over the notices gallery's stand-in for the game's name (`-noticesGallery callout`): shown once its
/// control settles, screenshot and audited, and never again once Got it is tapped.
final class FeatureCalloutUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testACalloutShowsAndGotItEndsItForGood() throws {
        let app = launch(["-resetForUITests", "YES"])
        let title = app.staticTexts["Switch between your games"]
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        try check(app, named: "callout")
        app.buttons["Got it"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 10))

        app.terminate()
        // XCTest ends a run the way a crash does: relaunched as after a clean ending (-appRun ended), so that no launch
        // notice covers the screen
        let again = launch(["-appRun", "ended"])
        XCTAssertTrue(again.staticTexts["Achaea"].waitForExistence(timeout: 30))
        XCTAssertFalse(again.staticTexts["Switch between your games"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testReturnIsGotIt() throws {
        let app = launch(["-resetForUITests", "YES"])
        let title = app.staticTexts["Switch between your games"]
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(title.waitForNonExistence(timeout: 10))
        app.terminate()
        let again = launch(["-appRun", "ended"])
        XCTAssertTrue(again.staticTexts["Achaea"].waitForExistence(timeout: 30))
        XCTAssertFalse(again.staticTexts["Switch between your games"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testACalloutAtTheLargestTextSize() throws {
        let app = launch(
            [
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-resetForUITests",
                "YES",
            ])
        XCTAssertTrue(app.buttons["Got it"].waitForExistence(timeout: 30))
        try check(app, named: "callout-largest-text")
    }

    @MainActor
    func testACalloutInDoubleLengthStringsAndRightToLeft() throws {
        let app = launch([
            "-NSDoubleLocalizedStrings", "YES", "-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection",
            "YES", "-resetForUITests", "YES",
        ])
        // The pseudolanguage doubles each string
        let gotIt = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Got it")).firstMatch
        XCTAssertTrue(gotIt.waitForExistence(timeout: 30))
        try check(app, named: "callout-double-length-right-to-left")
    }

    @MainActor
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-noticesGallery", "callout"] + arguments
        app.launch()
        return app
    }

    @MainActor
    private func check(_ app: XCUIApplication, named name: String) throws {
        // The popover fades in, and the audit reads a fading text's contrast against what shows through it
        sleep(1)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        // The callout alone: the gallery's stand-in under it is no screen of the app's
        let callout = app.descendants(matching: .any)["featureCallout"].firstMatch.frame
        try app.performAccessibilityAuditByType { issue in
            let inCallout = issue.element.map { callout.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            // Text that grows but not without limit is "partially" unsupported, as the first screen's tests leave it;
            // the screenshots at the largest size show it
            let ignored = inCallout != true || issue.compactDescription.contains("partially")
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            return ignored
        }
    }
}
