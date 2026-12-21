import XCTest

final class MapUITests: UITestCase {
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
}
