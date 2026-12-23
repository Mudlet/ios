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

    @MainActor
    func testASecondTapThatDragsZoomsTheMapAboutTheFinger() throws {
        let app = launch(["-uiTestScreen", "mapDrawn", "-mapSecondTouchWithin", "60"])
        let map = app.descendants(matching: .any)["Map of the game"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 30))
        // The player's room is in the middle; a little off it, as a zoom about the very middle leaves the map following
        let finger = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 4, dy: 4))
        let hall = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Great Hall'"))
            .firstMatch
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
}
