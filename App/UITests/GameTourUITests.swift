import XCTest

/// The game screen's tour over the notices gallery's stand-ins for the game screen (`-noticesGallery tour`): each step
/// in turn, screenshot and audited, and never again once seen.
final class GameTourUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private let titles = [
        "Welcome to Mudlet!", "The game window", "The input line", "Automate your game", "Make Mudlet yours",
        "That's it - have fun!",
    ]
    // What each step's ring is around, of the gallery's stand-ins; the first and last steps point at nothing
    private let lit = [1: "You stand in a forest clearing.", 2: "look", 3: "Scripts", 4: "More"]
    // The navigation bar's items, whose rings are checked for size too: the console's and the input line's are
    // larger than the text the test finds in them
    private let tight: Set = ["Scripts", "More"]

    @MainActor
    func testEachStepInTurnAndOnceOnly() throws {
        // The tour hides the screen under it from accessibility, so the controls are found before it starts
        let held = launch(["-resetForUITests", "YES", "-tourHeld", "YES"])
        XCTAssertTrue(held.staticTexts["look"].waitForExistence(timeout: 30))
        let frames = lit.mapValues { held.descendants(matching: .any)[$0].firstMatch.frame }
        held.terminate()

        let app = launch(["-resetForUITests", "YES"])
        for (index, title) in titles.enumerated() {
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 30), title)
            try check(app, named: "tour-\(index + 1)")
            let ring = app.descendants(matching: .any)["tourSpotlight"].firstMatch
            XCTAssertEqual(ring.exists, lit[index] != nil, title)
            if let lit = lit[index], let control = frames[index] {
                // The ring is where the control is on the screen, toolbar items' frames read in the navigation bar too
                XCTAssertTrue(ring.frame.contains(control), "\(title): \(ring.frame) around \(control)")
                if tight.contains(lit) {
                    // Desktop's margin of 6 on each side, and a point to spare
                    XCTAssertLessThanOrEqual(ring.frame.width, control.width + 14, title)
                    XCTAssertLessThanOrEqual(ring.frame.height, control.height + 14, title)
                }
            }
            app.buttons[index == titles.count - 1 ? "Finish" : "Next"].tap()
        }
        XCTAssertTrue(app.staticTexts[titles[titles.count - 1]].waitForNonExistence(timeout: 10))

        app.terminate()
        // XCTest ended the last run the way a crash does: as ended cleanly, so that no notice covers the screen
        let again = launch(["-appRun", "ended"])
        XCTAssertTrue(again.staticTexts["look"].waitForExistence(timeout: 30))
        XCTAssertFalse(again.staticTexts[titles[0]].waitForExistence(timeout: 5))
    }

    @MainActor
    func testBackAndSkip() throws {
        let app = launch(["-resetForUITests", "YES"])
        XCTAssertTrue(app.staticTexts[titles[0]].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["Back"].exists)
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts[titles[1]].waitForExistence(timeout: 10))
        app.buttons["Back"].tap()
        XCTAssertTrue(app.staticTexts[titles[0]].waitForExistence(timeout: 10))
        app.buttons["Skip tour"].tap()
        XCTAssertTrue(app.staticTexts[titles[0]].waitForNonExistence(timeout: 10))
    }

    @MainActor
    func testTheKeysReturnLeftArrowAndEscape() throws {
        let app = launch(["-resetForUITests", "YES"])
        XCTAssertTrue(app.staticTexts[titles[0]].waitForExistence(timeout: 30))
        app.pressKey(.return)
        XCTAssertTrue(app.staticTexts[titles[1]].waitForExistence(timeout: 10))
        app.pressKey(.leftArrow)
        XCTAssertTrue(app.staticTexts[titles[0]].waitForExistence(timeout: 10))
        for title in titles.dropFirst() {
            app.pressKey(.return)
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 10), title)
        }
        // The last step's Escape finishes, where Skip tour is not
        app.pressKey(.escape)
        XCTAssertTrue(app.staticTexts[titles[titles.count - 1]].waitForNonExistence(timeout: 10))
    }

    @MainActor
    func testATourSkippedPartwayDoesNotComeBack() throws {
        let app = launch(["-resetForUITests", "YES"])
        XCTAssertTrue(app.buttons["Next"].waitForExistence(timeout: 30))
        app.buttons["Next"].tap()
        app.buttons["Skip tour"].tap()
        XCTAssertTrue(app.staticTexts[titles[1]].waitForNonExistence(timeout: 10))
        app.terminate()
        let again = launch(["-appRun", "ended"])
        XCTAssertTrue(again.staticTexts["look"].waitForExistence(timeout: 30))
        XCTAssertFalse(again.staticTexts[titles[0]].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAHeldTourWaitsAndIsNotMarkedShown() throws {
        let app = launch(["-resetForUITests", "YES", "-tourHeld", "YES"])
        XCTAssertTrue(app.staticTexts["look"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts[titles[0]].waitForExistence(timeout: 5))
        app.terminate()
        let again = launch(["-appRun", "ended"])
        XCTAssertTrue(again.staticTexts[titles[0]].waitForExistence(timeout: 30))
    }

    @MainActor
    func testAStepAtTheLargestTextSize() throws {
        let app = launch([
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-resetForUITests",
            "YES",
        ])
        XCTAssertTrue(app.buttons["Next"].waitForExistence(timeout: 30))
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts[titles[1]].waitForExistence(timeout: 10))
        try check(app, named: "tour-largest-text")
        // The next step's words are taller than the card, and the down arrow brings the last of them, the up arrow the
        // title back. An iPad's card may have room for them all
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts[titles[2]].waitForExistence(timeout: 10))
        let next = app.buttons["Next"]
        let progress = app.staticTexts["Step 3 of 6"]
        XCTAssertGreaterThan(progress.frame.maxY, next.frame.minY)
        for _ in 0..<12 where progress.frame.maxY > next.frame.minY {
            app.pressKey(.downArrow)
            sleep(1)
        }
        XCTAssertLessThanOrEqual(progress.frame.maxY, next.frame.minY)
        try check(app, named: "tour-largest-text-scrolled")
        for _ in 0..<12 where app.staticTexts[titles[2]].frame.minY < card(app).frame.minY {
            app.pressKey(.upArrow)
            sleep(1)
        }
        XCTAssertGreaterThanOrEqual(app.staticTexts[titles[2]].frame.minY, card(app).frame.minY)
    }

    @MainActor
    func testAStepInDoubleLengthStringsAndRightToLeft() throws {
        let app = launch([
            "-NSDoubleLocalizedStrings", "YES", "-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection",
            "YES", "-resetForUITests", "YES",
        ])
        let next = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Next")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 30))
        next.tap()
        let second = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", titles[1])).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        try check(app, named: "tour-double-length-right-to-left")
    }

    @MainActor
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-noticesGallery", "tour"] + arguments
        app.launch()
        return app
    }

    @MainActor
    private func card(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'tourCard'")).firstMatch
    }

    @MainActor
    private func check(_ app: XCUIApplication, named name: String) throws {
        // A step's card may still be moving into place, and the audit reads what shows through it meanwhile
        sleep(1)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        // The card alone: the gallery's stand-ins under it are no screen of the app's, and VoiceOver skips them
        let cardFrame = card(app).frame
        let standIns = Set(lit.values)
        // The words of a step taller than the card, which scroll over its buttons
        let words = app.scrollViews.allElementsBoundByIndex.map(\.frame).filter {
            cardFrame.insetBy(dx: -1, dy: -1).contains($0)
        }
        try app.performAccessibilityAuditByType { issue in
            let onCard = issue.element.map {
                cardFrame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) && !standIns.contains($0.label)
            }
            // The contrast of a line partly scrolled out of them is measured with what lies past their edge (run
            // 52521199763's picture of "Step 2 of 6", black on white, cut across). testAStepAtTheLargestTextSize audits
            // that line whole too, scrolled up
            let cut =
                issue.auditType == .contrast
                && issue.element.map { element in
                    words.contains {
                        element.frame.intersects($0)
                            && (element.frame.minY < $0.minY - 1 || element.frame.maxY > $0.maxY + 1)
                    }
                } == true
            // Text that grows but not without limit is "partially" unsupported, as the first screen's tests leave it;
            // the screenshots at the largest size show it
            let ignored = onCard != true || cut || issue.compactDescription.contains("partially")
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            return ignored
        }
    }
}
