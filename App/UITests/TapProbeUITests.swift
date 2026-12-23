import XCTest

/// A probe, never to be merged: how often a tap on a listed game is lost on an iPad, and after what
final class TapProbeUITests: UITestCase {
    @MainActor
    private func press(_ way: String, times: Int, before: (XCUIApplication) -> Void) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        var lost = 0
        for turn in 1...times {
            let app = launch()
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
            before(app)
            let row = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'"))
                .firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            let from = Date()
            row.tap()
            let opened = app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 8)
            if !opened { lost += 1 }
            print("TAPPROBE \(way) \(turn): \(opened ? "opened" : "LOST") tapped from \(from)")
        }
        print("TAPPROBE \(way): \(lost) lost of \(times)")
    }

    @MainActor
    func testAtOnce() throws { try press("at once", times: 15) { _ in } }

    @MainActor
    func testAfterLooking() throws {
        try press("after looking", times: 12) { app in
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
            self.scrollTo(row, in: app)
            for _ in 0..<30 where !row.isHittable { app.swipeDown(velocity: .slow) }
        }
    }

    @MainActor
    func testAfterASheet() throws {
        try press("after a sheet", times: 12) { app in
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add a game'")).firstMatch.tap()
            XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 10))
            app.buttons["Cancel"].tap()
            XCTAssertTrue(app.textFields["Name"].waitForNonExistence(timeout: 10))
        }
    }
}
