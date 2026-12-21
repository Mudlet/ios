import XCTest

// The script editor's designs other than the current one, and the library's row that picks between them
final class ScriptDesignsUITests: UITestCase {
    @MainActor
    func testWorkbenchOpensAFolderInPlaceAndItsLastRowGoesBackToTheCurrentDesign() throws {
        let app = launch(["-uiTestScreen", "scriptsWorkbench"])
        let combat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Combat'")).firstMatch
        XCTAssertTrue(combat.waitForExistence(timeout: 30), "the triggers' tree, the first kind's")
        let triggers = app.buttons["Triggers 1"]
        XCTAssertTrue(triggers.isSelected, "the triggers' button, with the one trigger not a folder")
        let hit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You hit'")).firstMatch
        XCTAssertFalse(hit.exists, "a folder starts closed")
        combat.tap()
        XCTAssertTrue(hit.waitForExistence(timeout: 5), "the folder opens in place")
        screenshot(app, named: "workbench-library")
        // The rows' text the audit takes for cut, shown whole: `waivesListRowTextClipped`
        try audit(app, waiving: true)
        combat.tap()
        XCTAssertTrue(hit.waitForNonExistence(timeout: 5), "and closes again")

        app.buttons["Aliases 0"].tap()
        XCTAssertTrue(app.buttons["Aliases 0"].isSelected)
        XCTAssertTrue(app.staticTexts["Nothing here yet"].waitForExistence(timeout: 5))
        XCTAssertFalse(combat.exists)

        let design = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Script editor design'")).firstMatch
        scrollTo(design, in: app)
        XCTAssertTrue(design.label.contains("Workbench"))
        design.tap()
        let current = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Current'"))
            .firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 5), "the menu lists the designs")
        current.tap()
        XCTAssertTrue(app.buttons["Aliases 0"].waitForNonExistence(timeout: 5), "the library follows at once")
        XCTAssertTrue(design.waitForExistence(timeout: 5))
        XCTAssertTrue(design.label.contains("Current"))
    }
}
