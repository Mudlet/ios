import XCTest

// The colour dialog and the language sheet, each audited and photographed as players see them: in light and dark, at
// the largest text size, and right to left
final class AppearanceUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
        super.tearDown()
    }

    @MainActor
    func testColourDialog() throws {
        try checkColourDialog(named: "colour-dialog")
    }

    @MainActor
    func testColourDialogInDarkMode() throws {
        XCUIDevice.shared.appearance = .dark
        try checkColourDialog(named: "colour-dialog-dark")
    }

    @MainActor
    func testColourDialogAtTheLargestTextSize() throws {
        try checkColourDialog(
            named: "colour-dialog-largest-text",
            arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    }

    @MainActor
    func testColourDialogRightToLeft() throws {
        try checkColourDialog(
            named: "colour-dialog-right-to-left",
            arguments: ["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"])
    }

    @MainActor
    func testLanguageSheet() throws {
        let app = launch()
        open(app, page: "Appearance")
        tap(app, row: "Language")
        XCTAssertTrue(app.staticTexts["English"].waitForExistence(timeout: 10))
        try check(app, named: "language-sheet")
    }

    @MainActor
    private func checkColourDialog(named name: String, arguments: [String] = []) throws {
        let app = launch(arguments: arguments)
        open(app, page: "Colours")
        tap(app, row: "Foreground")
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 10))
        try check(app, named: name)
    }

    @MainActor
    private func launch(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += arguments
        app.launch()
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 30))
        settings.tap()
        return app
    }

    // A page's link is read with its summary, and a row's button with its value, so each is found by how it starts
    @MainActor
    private func open(_ app: XCUIApplication, page: String) {
        let link = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", page)).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()
    }

    @MainActor
    private func tap(_ app: XCUIApplication, row: String) {
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
    }

    @MainActor
    private func check(_ app: XCUIApplication, named name: String) throws {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        // As the first screen's: a navigation bar's text is UIKit's, which caps its size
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
