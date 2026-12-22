import XCTest

final class MapUITests: UITestCase {
    @MainActor
    func testShareMapOffersItToOtherAppsAndTheMenuWorksAfter() throws {
        let app = launch(["-uiTestScreen", "mapDrawn"])
        let menu = app.buttons["Map file"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        menu.tap()
        app.buttons["Share map…"].tap()
        let apps = app.otherElements["ActivityListView"]
        XCTAssertTrue(apps.waitForExistence(timeout: 15))
        screenshot(app, named: "map-share")
        apps.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(apps.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Map saved"].exists, "nothing was saved where the player chose")
        XCTAssertFalse(app.staticTexts["Saving the map…"].exists)
        menu.tap()
        XCTAssertTrue(app.buttons["Share map…"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testHidingTheMapInTheCornerSaysWhereToShowItAgainAndUndoes() throws {
        let app = launch(["-uiTestScreen", "mapCorner"])
        // The map itself, whatever room it names
        let corner = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Small map of'")).firstMatch
        XCTAssertTrue(corner.waitForExistence(timeout: 30), "the map in the corner, by default")
        let controls = app.buttons["Show the map's controls"]
        controls.tap()
        app.buttons["Hide the small map"].tap()
        let notice = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Small map hidden'")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(corner.waitForNonExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssertTrue(corner.waitForExistence(timeout: 5), "Undo shows the map in the corner again")
        XCTAssertFalse(notice.exists)
        // Hidden again for the audit, last, as it takes longer than the ten seconds the notice stays
        controls.tap()
        app.buttons["Hide the small map"].tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        screenshot(app, named: "map-corner-hidden")
        try audit(app)
    }

    // A focused field has a key before the app's key commands
    @MainActor
    func testEscapeFromTheInputLineHidesTheMapsControlsFirst() throws {
        let app = launch(["-uiTestScreen", "mapCorner"])
        let controls = app.buttons["Show the map's controls"]
        XCTAssertTrue(controls.waitForExistence(timeout: 30))
        let line = app.textFields["Command"]
        line.tap()
        line.typeText("lok")
        controls.tap()
        let hide = app.buttons["Hide the small map"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: line)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the line has the focus")
        app.pressKey(.escape)
        XCTAssertTrue(hide.waitForNonExistence(timeout: 5), "Esc hides the controls")
        app.pressKey("x")
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "lokx"), object: line)
        XCTAssertEqual(
            XCTWaiter().wait(for: [typed], timeout: 5), .completed, "the field holds \(line.value ?? "nothing")")
    }

    @MainActor
    func testASecondTapThatDragsZoomsTheMapAboutTheFinger() throws {
        let app = launch(["-uiTestScreen", "mapDrawn", "-mapSecondTouchWithin", "60"])
        let map = app.descendants(matching: .any)["Map of the game"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 30))
        // The player's room is in the middle; a little off it, as a zoom about the very middle leaves the map following
        let finger = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 4, dy: 4))
        // The room's card: what the map says of the player's place begins the same, "Great Hall (1) in Castle"
        let hall = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Great Hall' AND label CONTAINS 'room 1'")).firstMatch
        finger.tap()
        XCTAssertTrue(hall.waitForExistence(timeout: 5), "a tap shows the room under it")
        app.buttons["Close the room"].tap()
        XCTAssertTrue(hall.waitForNonExistence(timeout: 5))

        finger.press(forDuration: 0.05, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: 100)))
        let moved = NSPredicate(format: "value CONTAINS 'not following you'")
        expectation(for: moved, evaluatedWith: map)
        waitForExpectations(timeout: 5)
        screenshot(app, named: "map-zoomed-by-drag")
        XCTAssertFalse(hall.exists, "the drag was no tap")
        // Still under the finger, where a pan would have taken it 100 points down
        finger.tap()
        XCTAssertTrue(hall.waitForExistence(timeout: 5), "zoomed about the finger")
    }

    @MainActor
    func testShareMapOffersItToOtherAppsAndTheMenuWorksAfter() throws {
        let app = launch(["-uiTestScreen", "map"])
        let menu = app.buttons["Map file"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        menu.tap()
        app.buttons["Share map…"].tap()
        let apps = app.otherElements["ActivityListView"]
        XCTAssertTrue(apps.waitForExistence(timeout: 15))
        screenshot(app, named: "map-share")
        apps.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(apps.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Map saved"].exists, "nothing was saved where the player chose")
        XCTAssertFalse(app.staticTexts["Saving the map…"].exists)
        menu.tap()
        XCTAssertTrue(app.buttons["Share map…"].waitForExistence(timeout: 5))
    }
    }

}
