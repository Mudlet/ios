import XCTest

/// A probe, never to be merged: how often a tap on a listed game is lost on an iPad, and after what
final class TapProbeUITests: UITestCase {
    @MainActor
    private func press(_ way: String, times: Int, before: (XCUIApplication) -> Void) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        var lost = 0
        let name = way == "second game" ? "Achaea" : "Abandoned Realms"
        for turn in 1...times {
            let app = launch()
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
            before(app)
            let row = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name))
                .firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            let from = Date()
            row.tap()
            let opened = app.navigationBars[name].waitForExistence(timeout: 8)
            if !opened { lost += 1 }
            print("TAPPROBE \(way) \(turn): \(opened ? "opened" : "LOST") tapped from \(from)")
        }
        print("TAPPROBE \(way): \(lost) lost of \(times)")
    }

    /// As the tests that lost one: the row looked for as they do, half a minute of the audit's questions, then the tap
    @MainActor
    func testAfterLooking() throws {
        try press("after looking", times: 14) { app in
            let name = "Abandoned Realms"
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '\(name)'")).firstMatch
            self.scrollTo(row, in: app)
            for _ in 0..<30 where app.uncovered(row) == nil { app.swipeDown(velocity: .slow) }
        }
    }

    /// As the tests that lost one: the row looked for as they do, half a minute of the audit's questions, then the tap
    @MainActor
    func testAfterLookingAgain() throws {
        try press("after looking", times: 14) { app in
            let name = "Abandoned Realms"
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '\(name)'")).firstMatch
            self.scrollTo(row, in: app)
            for _ in 0..<30 where app.uncovered(row) == nil { app.swipeDown(velocity: .slow) }
        }
    }

    /// As the tests that lost one: the row looked for as they do, half a minute of the audit's questions, then the tap
    @MainActor
    func testAfterLookingOnceMore() throws {
        try press("after looking", times: 14) { app in
            let name = "Abandoned Realms"
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '\(name)'")).firstMatch
            self.scrollTo(row, in: app)
            for _ in 0..<30 where app.uncovered(row) == nil { app.swipeDown(velocity: .slow) }
        }
    }
}
