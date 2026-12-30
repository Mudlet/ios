import XCTest

// The colour dialog and the language sheet, each audited and photographed as players see them: in light and dark, at
// the largest text size, and right to left
final class AppearanceUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testColourDialog() throws {
        try checkColourDialog(named: "colour-dialog")
    }

    @MainActor
    func testColourDialogInDarkMode() throws {
        // Not XCUIDevice's appearance, which says it is dark while CI's simulator stays light (run 52640171459)
        try checkColourDialog(named: "colour-dialog-dark", arguments: ["-uiTestDark", "YES"], lightness: 0..<0.3)
    }

    @MainActor
    func testColourDialogAtTheLargestTextSize() throws {
        try checkColourDialog(named: "colour-dialog-largest-text", arguments: Self.largestText)
    }

    // The audits above open the dialog over nothing; this is the way a player reaches it at that size
    @MainActor
    func testTheColourDialogOpensFromSettingsAtTheLargestTextSize() throws {
        let app = launch(arguments: Self.largestText)
        open(app, page: "Colours")
        tap(app, row: "Foreground")
        // Not the colour's field, which at this size is below the fold, and not made until scrolled to
        XCTAssertTrue(app.staticTexts["Quick picks"].waitForExistence(timeout: 30))
    }

    private static let largestText = [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]

    @MainActor
    func testColourDialogRightToLeft() throws {
        try checkColourDialog(
            named: "colour-dialog-right-to-left",
            arguments: ["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"])
    }

    // Kept as the dialog closes on OK, and nothing kept on Cancel
    @MainActor
    func testAQuickPickIsKeptOnOKAndNotOnCancel() throws {
        let app = launch()
        open(app, page: "Colours")
        tap(app, row: "Foreground")
        app.buttons["Red"].tap()
        app.buttons["Cancel"].tap()
        // The colour is kept as the sheet finishes closing, a frame or more after its buttons go
        XCTAssertTrue(app.buttons["Cancel"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(row(app, "Foreground", showing: "#800000").waitForExistence(timeout: 2))
        XCTAssertTrue(row(app, "Foreground", showing: "#c0c0c0").exists)

        tap(app, row: "Foreground")
        app.buttons["Red"].tap()
        app.buttons["OK"].tap()
        XCTAssertTrue(row(app, "Foreground", showing: "#800000").waitForExistence(timeout: 5))
    }

    // Return is OK's too, but not with the focus on another colour, which it picks
    @MainActor
    func testTheArrowsGoThroughTheQuickPicksAndReturnPicksOne() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's keyboard focus")
        let app = launch(arguments: UITestCase.lastingKeyboard)
        open(app, page: "Colours")
        tap(app, row: "Foreground")
        XCTAssertTrue(app.buttons["OK"].waitForExistence(timeout: 10))
        // Black, then the one beside it
        app.pressKey(.downArrow)
        app.pressKey(.rightArrow)
        app.pressKey(.return)
        let red = app.buttons.matching(NSPredicate(format: "label == 'Red' AND selected == YES")).firstMatch
        XCTAssertTrue(red.waitForExistence(timeout: 5), "picked")
        XCTAssertFalse(app.buttons["OK"].waitForNonExistence(timeout: 2), "the dialog is still open")
        app.pressKey(.return)
        XCTAssertTrue(app.buttons["OK"].waitForNonExistence(timeout: 5), "and once more is OK")
        XCTAssertTrue(row(app, "Foreground", showing: "#800000").waitForExistence(timeout: 5))
    }

    // OK waits for a whole colour; Return in the field keeps one
    @MainActor
    func testATypedColourIsKeptOnReturnOnlyWhenWhole() throws {
        let app = launch()
        open(app, page: "Colours")
        tap(app, row: "Foreground")
        XCTAssertTrue(app.staticTexts["Quick picks"].waitForExistence(timeout: 10))
        let field = app.textFields.firstMatch
        // An iPad's sheet can be too short for the list to have made it
        if !field.waitForExistence(timeout: 2) {
            // The dialog's own list, as Settings has two behind it
            let list = app.collectionViews.containing(.staticText, identifier: "Quick picks").firstMatch.frame
            for _ in 0..<6 where !field.exists { scroll(app, in: list, down: true) }
        }
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        // Below the sheet's fold on an iPhone, where the tap at its end below would land on nothing: an element's own
        // tap scrolls it into view first, and a swipe would drag the colour field above it
        field.tap()
        // A tap at the field's trailing end puts the caret after "#c0c0c0", which seven deletes then clear
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7) + "#12")
        // The keys can still be arriving as `typeText` returns
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '#12'"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [typed], timeout: 30), .completed)
        XCTAssertTrue(app.staticTexts["Not a colour yet"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["OK"].isEnabled)
        field.typeText("\n")
        XCTAssertFalse(
            app.buttons["OK"].waitForNonExistence(timeout: 2), "Return on a partial colour leaves the dialog open")
        // The field keeps the keyboard after a Return it refuses
        field.typeText("3456\n")
        XCTAssertTrue(row(app, "Foreground", showing: "#123456").waitForExistence(timeout: 5))
    }

    @MainActor
    func testLanguageSheet() throws {
        let app = launch(screen: "languageSheet")
        XCTAssertTrue(app.staticTexts["English"].waitForExistence(timeout: 30))
        try check(app, named: "language-sheet")
    }

    @MainActor
    func testTheLanguageSheetOpensFromAppearance() throws {
        let app = launch()
        open(app, page: "Appearance")
        tap(app, row: "Language")
        XCTAssertTrue(app.staticTexts["English"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testAFontPickedIsTheSettingsAndTheList() throws {
        let app = launch()
        open(app, page: "Appearance")
        tap(app, row: "Font")
        let ubuntu = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Ubuntu Mono")).firstMatch
        XCTAssertTrue(ubuntu.waitForExistence(timeout: 10))
        XCTAssertFalse(ubuntu.isSelected)
        app.tapUncovered(ubuntu)
        // Picking one closes the list
        XCTAssertTrue(app.buttons["Add a font file"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(row(app, "Font", showing: "Ubuntu Mono").waitForExistence(timeout: 5))

        tap(app, row: "Font")
        XCTAssertTrue(app.buttons["Add a font file"].waitForExistence(timeout: 10))
        XCTAssertTrue(ubuntu.isSelected)
    }

    @MainActor
    private func checkColourDialog(
        named name: String, arguments: [String] = [], lightness expected: Range<CGFloat>? = nil
    ) throws {
        let app = launch(screen: "colourDialog", arguments: arguments)
        // Its first heading: at the largest text size the colour's field is below the fold, which a list makes only
        // once it scrolls into view
        XCTAssertTrue(app.staticTexts["Quick picks"].waitForExistence(timeout: 30))
        if let expected {
            // Beside the rows, which lie some way in from the list's edge
            let list = app.collectionViews.firstMatch.frame
            let white = try lightness(of: app, at: CGPoint(x: list.minX + 3, y: list.midY))
            XCTAssertTrue(expected.contains(white), "the dialog's background is \(white) of white")
        }
        try check(app, named: name)
    }

    /// How light the app is drawn at a point, from 0, black, to 1
    @MainActor
    private func lightness(of app: XCUIApplication, at point: CGPoint) throws -> CGFloat {
        let picture = app.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // Of a byte for each colour, as they are read below
        format.preferredRange = .standard
        let dot = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in
            picture.draw(at: CGPoint(x: -point.x, y: -point.y))
        }
        let data = try XCTUnwrap(dot.cgImage?.dataProvider?.data as Data?)
        // Its colours are near grey, whose bytes are all as light, in whichever order; the fourth is the alpha
        return CGFloat(data.prefix(4).sorted()[1]) / 255
    }

    @MainActor
    private func launch(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // Each test starts from a new install's colours, as a kept one would carry into the next
        app.launchArguments +=
            arguments + UITestCase.noNotificationsExplanation + UITestCase.noGameTour + UITestCase.noCallouts
            + UITestCase.fakeEngine
            + UITestCase.reset
        app.launch()
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 30))
        settings.tap()
        return app
    }

    /// A test screen (`UITestScreens`) in place of the start screen
    @MainActor
    private func launch(screen: String, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments +=
            arguments + ["-uiTestScreen", screen] + UITestCase.noGameTour + UITestCase.noCallouts + UITestCase.reset
        app.launch()
        return app
    }

    // A page's link is read with its summary, and a row's button with its value, so each is found by how it starts
    @MainActor
    private func open(_ app: XCUIApplication, page: String) {
        tap(app, row: page)
        XCTAssertTrue(
            app.navigationBars[page].waitForExistence(timeout: 10), "\(page) did not open: \(app.debugDescription)")
    }

    // A list makes its rows only as they scroll into view, and at the largest text size most are below the fold
    @MainActor
    private func tap(_ app: XCUIApplication, row: String) {
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
        _ = button.waitForExistence(timeout: 5)
        scrollTo(button, in: app)
        XCTAssertTrue(button.exists, "no row \(row) in \(app.debugDescription)")
        app.tapUncovered(button)
    }

    /// Swipes up until the element is on screen
    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        app.scrollUncovered(element, swipes: 10)
    }

    /// Drags the list at `frame` a third of its height, less than is in view at once, with no fling to pass a row over.
    /// By its edge, beside the rows, as the colour field takes a drag for itself
    @MainActor
    private func scroll(_ app: XCUIApplication, in frame: CGRect, down: Bool) {
        let ends = [0.75, 0.4].map {
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.minX + frame.width * 0.01, dy: frame.minY + frame.height * $0))
        }
        (down ? ends[0] : ends[1]).press(
            forDuration: 0.05, thenDragTo: down ? ends[1] : ends[0], withVelocity: .default, thenHoldForDuration: 0.3)
    }

    @MainActor
    private func check(_ app: XCUIApplication, named name: String) throws {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        // As the first screen's: a navigation bar's text is UIKit's, which caps its size
        let bars = app.navigationBars.allElementsBoundByIndex.map(\.frame)
        // On an iPad's sheet a row can be half below the list's foot, where the audit measures its contrast against what
        // is beyond: each is audited again below, scrolled to whole
        let list = app.collectionViews.firstMatch.frame
        var cut: [(type: XCUIElement.ElementType, label: String)] = []
        func called(_ type: XCUIElement.ElementType, _ label: String) -> XCUIElementQuery {
            app.descendants(matching: type).matching(NSPredicate(format: "label == %@", label))
        }
        try app.performAccessibilityAuditByType { issue in
            // As the first screen's, findings that name no element leave nothing to fix
            var ignored = true
            if let element = issue.element {
                ignored = false
                let inABar = bars.contains { $0.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) }
                switch issue.auditType {
                case .dynamicType:
                    ignored = inABar || issue.compactDescription.contains("partially")
                case .textClipped:
                    ignored = inABar
                case .contrast where inABar && element.elementType == .staticText && element.label == "Foreground":
                    // The dialog's title, which the audit misread in dark: white on near black in its own picture (run
                    // 52650404943). Only while its crop, attached, is readable
                    let crop = element.screenshot()
                    ignored = UITestCase.isReadable(crop.image)
                    let attached = XCTAttachment(screenshot: crop)
                    attached.name = "\(name)-title-crop"
                    attached.lifetime = .keepAlways
                    self.add(attached)
                case .contrast where !list.contains(element.frame) && list.intersects(element.frame):
                    // Only one that is found again by its label
                    ignored = !element.label.isEmpty && called(element.elementType, element.label).count == 1
                    if ignored { cut.append((element.elementType, element.label)) }
                default:
                    ignored = false
                }
            }
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            // Probe: every finding, none failing
            if issue.auditType == .contrast, let element = issue.element {
                let crop = element.screenshot()
                print("DARKAUDIT \(name) '\(element.label)' \(element.frame): \(UITestCase.contrast(in: crop.image)), \(issue.detailedDescription)")
                let kept = XCTAttachment(screenshot: crop); kept.name = "\(name)-found-\(element.label.prefix(30))"; kept.lifetime = .keepAlways; self.add(kept)
            } else if issue.auditType == .contrast { print("DARKAUDIT \(name) no element, \(issue.detailedDescription)") }
            return true
        }
        print("DARKAUDIT \(name) over")
        if name.contains("dark") { XCTFail("the end: the log is kept of a failure alone"); return }
        for (type, label) in cut {
            let row = called(type, label).firstMatch
            func whole() -> Bool { row.exists && list.intersection(app.reachable).contains(row.frame) }
            // Down, then up past where it was, as the other audits, drawing the text larger, leave the list anywhere
            for drag in 0..<18 where !whole() { scroll(app, in: list, down: drag < 6) }
            XCTAssertTrue(whole(), "\(label) scrolled to whole")
            try app.performAccessibilityAudit(for: .contrast) { issue in
                guard let element = issue.element, element.label == label else { return true }
                print("audit: FOUND \(issue.compactDescription) on '\(label)' \(element.frame), scrolled to whole")
                return false
            }
        }
    }

    /// The row `label`, read with its value, as a colour's "#rrggbb"
    @MainActor
    private func row(_ app: XCUIApplication, _ label: String, showing value: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", label, value)).firstMatch
    }
}
