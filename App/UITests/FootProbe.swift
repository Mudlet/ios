import XCTest

/// A probe, never to be merged: whether a player gets the library's foot left where the keyboard was
final class FootProbe: UITestCase {
    @MainActor
    private func look(_ design: String, animated: Bool, swipes: Bool) {
        let app = launch(
            ["-uiTestScreen", design] + (animated ? ["-keepsAnimations", "YES"] : []))
        let field = design.contains("Recipes") ? app.textFields.firstMatch : app.textViews["Lua"]
        if design == "scripts" {
            for row in ["Triggers", "Combat", "You hit"] {
                let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
                XCTAssertTrue(button.waitForExistence(timeout: 30), row)
                Thread.sleep(forTimeInterval: 1)
                button.tap()
            }
        }
        if !field.waitForExistence(timeout: 20) { print("FOOT", design, "no field"); return }
        scrollTo(field, in: app)
        field.tap()
        let up = app.keyboards.firstMatch.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        screenshot(app, named: "typing-\(design)-\(animated)-\(swipes)")
        if swipes {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.3)).press(
                forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)))
        } else {
            app.navigationBars.buttons.firstMatch.tap()
        }
        for turn in 0..<3 {
            Thread.sleep(forTimeInterval: turn == 0 ? 1 : 3)
            let search = app.searchFields.firstMatch
            let foot = app.buttons["gameStrip"]
            let kinds = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Aliases'")).firstMatch
            print(
                "FOOT", design, "animated", animated, "swipes", swipes, "reduced", UIAccessibility.isReduceMotionEnabled,
                "wasUp", up, "turn", turn, "keyboard", app.keyboards.firstMatch.exists,
                "strip", foot.exists ? "\(foot.frame)" : "none", "kinds", kinds.exists ? "\(kinds.frame)" : "none",
                "search", search.exists ? "\(search.frame)" : "none", "bar", app.navigationBars.firstMatch.identifier)
        }
        screenshot(app, named: "foot-\(design)-\(animated)-\(swipes)")
        app.terminate()
    }

    @MainActor
    private func all(animated: Bool, swipes: Bool) {
        for design in ["scriptsWorkbenchItem", "scriptsRecipesItem", "scripts"] {
            look(design, animated: animated, swipes: swipes)
        }
        XCTFail("a probe, failed to keep its log")
    }

    @MainActor func testStillBack() { all(animated: false, swipes: false) }
    @MainActor func testStillSwipe() { all(animated: false, swipes: true) }
    @MainActor func testAnimatedBack() { all(animated: true, swipes: false) }
    @MainActor func testAnimatedSwipe() { all(animated: true, swipes: true) }
}
