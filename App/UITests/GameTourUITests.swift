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
    // What each spotlit step's ring is around, of the gallery's stand-ins
    private let lit = [1: "You stand in a forest clearing.", 2: "look", 3: "Scripts", 4: "More"]

    @MainActor
    func testEachStepInTurnAndOnceOnly() throws {
        let app = launch(["-resetForUITests", "YES"])
        for (index, title) in titles.enumerated() {
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 30), title)
            try check(app, named: "tour-\(index + 1)")
            // The first and last steps point at nothing; each between at its control, the navigation bar's too
            let spotlit = index > 0 && index < titles.count - 1
            XCTAssertEqual(card(app).identifier, spotlit ? "tourCard.spotlit" : "tourCard", title)
            if let lit = lit[index] {
                // The ring is where the control is on the screen, toolbar items' frames read in the navigation bar too
                let ring = app.descendants(matching: .any)["tourSpotlight"].firstMatch
                let control = app.descendants(matching: .any)[lit].firstMatch
                XCTAssertTrue(ring.frame.contains(control.frame), "\(title): \(ring.frame) around \(control.frame)")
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
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.staticTexts[titles[1]].waitForExistence(timeout: 10))
        app.typeKey(.leftArrow, modifierFlags: [])
        XCTAssertTrue(app.staticTexts[titles[0]].waitForExistence(timeout: 10))
        for title in titles.dropFirst() {
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 10), title)
        }
        // The last step's Escape finishes, where Skip tour is not
        app.typeKey(.escape, modifierFlags: [])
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
        try app.performAccessibilityAudit { issue in
            let onCard = issue.element.map { cardFrame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            // Text that grows but not without limit is "partially" unsupported, as the first screen's tests leave it;
            // the screenshots at the largest size show it
            let ignored = onCard != true || issue.compactDescription.contains("partially")
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            return ignored
        }
    }
}
