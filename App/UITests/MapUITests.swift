import XCTest

final class MapUITests: UITestCase {
    @MainActor
    func testHidingTheMapInTheCornerSaysWhereToShowItAgainAndUndoes() throws {
        let app = launch(["-uiTestScreen", "mapCorner"])
        let controls = app.buttons["Show the map's controls"]
        XCTAssertTrue(controls.waitForExistence(timeout: 30), "the map in the corner, by default")
        controls.tap()
        app.buttons["Hide the small map"].tap()
        let notice = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Small map hidden'")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(controls.waitForNonExistence(timeout: 5))
        screenshot(app, named: "map-corner-hidden")
        try audit(app)
        app.buttons["Undo"].tap()
        XCTAssertTrue(controls.waitForExistence(timeout: 5), "Undo shows the map in the corner again")
        XCTAssertFalse(notice.exists)
    }
}
