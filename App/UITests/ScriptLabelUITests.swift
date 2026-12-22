import XCTest

/// Fingers on a script's labels, on the debug screen `scriptLabels`, whose game's text says what the engine was sent
final class ScriptLabelUITests: UITestCase {
    @MainActor
    private func openLabels() -> XCUIApplication {
        let app = launch(["-uiTestScreen", "scriptLabels"])
        XCTAssertTrue(label(app, "heal").waitForExistence(timeout: 30), "the script's labels")
        return app
    }

    @MainActor
    private func label(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "scriptLabel")
            .matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    @MainActor
    private func sent(_ app: XCUIApplication, _ event: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", event)).firstMatch
    }

    @MainActor
    func testATapOnALabelIsAClick_andOneBesideASmallOneToo() throws {
        let app = openLabels()
        let heal = label(app, "heal")
        screenshot(app, named: "script-labels")
        heal.tap()
        XCTAssertTrue(sent(app, "heal press 1").waitForExistence(timeout: 5))
        XCTAssertTrue(sent(app, "heal release 1").waitForExistence(timeout: 5))
        XCTAssertFalse(sent(app, "heal doubleClick").exists)

        // Under it, within a finger's size of its middle; another tap this soon is a double click's
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(heal.frame.height, 30, "small enough for this to be outside it")
        heal.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: 19)).tap()
        heal.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        XCTAssertTrue(sent(app, "heal doubleClick 1").waitForExistence(timeout: 5))
        let presses = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'heal press 1'")).count
        XCTAssertGreaterThanOrEqual(presses, 2, "the tap beside it was sent")
    }

    @MainActor
    func testAFingerHeldOnALabelIsTheRightButton_andShowsItsToolTip() throws {
        let app = openLabels()
        label(app, "heal").press(forDuration: 1)
        // First, as it goes after 4 seconds
        XCTAssertTrue(app.staticTexts["Casts heal on you"].waitForExistence(timeout: 3))
        screenshot(app, named: "script-label-tool-tip")
        XCTAssertTrue(sent(app, "heal press 2").waitForExistence(timeout: 5))
        XCTAssertTrue(sent(app, "heal release 2").waitForExistence(timeout: 5))
        XCTAssertFalse(sent(app, "heal press 1").exists)
    }

    @MainActor
    func testADragInAScrollBoxScrollsIt_andATapThereIsAClick() throws {
        let app = openLabels()
        let first = label(app, "first")
        let before = first.frame.minY
        let middle = first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // Slowly, and still at its end: flung, the label goes out of the box
        middle.press(
            forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -40)), withVelocity: .slow,
            thenHoldForDuration: 0.3)
        XCTAssertLessThan(first.frame.minY, before - 5, "the box scrolled")
        XCTAssertGreaterThan(first.frame.minY, before - 60, "by about as much as the finger moved")
        XCTAssertFalse(sent(app, "first press").exists, "and its label heard nothing of it")
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        screenshot(app, named: "script-label-in-a-scrolled-box")
        XCTAssertTrue(sent(app, "first press 1").waitForExistence(timeout: 5), "\(first.frame), at first \(before)")
    }

    @MainActor
    func testALabelsLinkIsStillFollowed() throws {
        let app = openLabels()
        label(app, "Read the news").coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        XCTAssertTrue(sent(app, "news follows send:news").waitForExistence(timeout: 5))
    }

    // A finger held on it is the label's right button, which must not send the link's command as it lifts
    @MainActor
    func testAFingerHeldOnALabelsLinkDoesNotFollowIt() throws {
        let app = openLabels()
        label(app, "Read the news").coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 1)
        XCTAssertTrue(sent(app, "news release 2").waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(sent(app, "news follows").exists)
    }

    // An iPad's mouse, which goes from the label onto the game's text in one move after its click
    @MainActor
    func testAMouseEntersALabel_clicksIt_andLeavesIt() throws {
        try XCTSkipUnless(XCUIDevice.shared.supportsPointerInteraction, "no pointer on this device")
        let app = openLabels()
        let heal = label(app, "heal")
        let beside = heal.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(
            CGVector(dx: 0, dy: 60))
        beside.hover()
        heal.hover()
        XCTAssertTrue(sent(app, "heal enter").waitForExistence(timeout: 5))
        beside.hover()
        XCTAssertTrue(sent(app, "heal leave").waitForExistence(timeout: 5))

        heal.click()
        XCTAssertTrue(sent(app, "heal press 1").waitForExistence(timeout: 5))
        XCTAssertTrue(sent(app, "heal release 1").waitForExistence(timeout: 5))
        beside.hover()
        let leaves = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'heal leave'"))
        expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: leaves)
        waitForExpectations(timeout: 5)

        heal.rightClick()
        XCTAssertTrue(sent(app, "heal press 2").waitForExistence(timeout: 5))
        XCTAssertFalse(sent(app, "heal doubleClick").exists)
    }

    // Rows of a menu, smaller than a finger: each takes the taps on itself, though the next one's reach would cover it
    @MainActor
    func testEachOfAMenusSmallRowsTakesItsOwnTap() throws {
        let app = openLabels()
        for row in ["north", "south", "east"] {
            label(app, row).tap()
            XCTAssertTrue(sent(app, "\(row) press 1").waitForExistence(timeout: 5), row)
        }
    }

    // Probe: what a UI test's pointer reaches, each printed, so that one that misses hides none of the rest
    @MainActor
    func testProbeWhatAPointerReaches() throws {
        try XCTSkipUnless(XCUIDevice.shared.supportsPointerInteraction, "no pointer on this device")
        continueAfterFailure = true
        let app = openLabels()
        var missed: [String] = []
        func check(_ what: String, _ said: String) {
            let came = sent(app, said).waitForExistence(timeout: 3)
            print("PROBE \(what): \(came)")
            if !came { missed.append(what) }
        }
        for name in ["onhover", "continuous", "shaped", "gestured", "helped", "uikit"] {
            app.descendants(matching: .any).matching(identifier: "hover-" + name).firstMatch.hover()
            check("hover \(name)", "\(name) entered")
        }
        label(app, "first").hover()
        check("hover a label", "first enter")
        let heal = label(app, "heal")
        heal.hover()
        check("hover heal", "heal enter")
        screenshot(app, named: "probe-hover")
        heal.click()
        check("click heal, press", "heal press 1")
        check("click heal, release", "heal release 1")
        check("click heal, enter", "heal enter")
        app.descendants(matching: .any).matching(identifier: "hover-onhover").firstMatch.hover()
        check("hover away, leave", "heal leave")
        heal.rightClick()
        check("right click heal", "heal press 2")
        screenshot(app, named: "probe-end")
        XCTAssertEqual(missed, [])
    }
}
