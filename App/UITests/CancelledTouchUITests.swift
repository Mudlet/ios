import XCTest

/// A probe, never to be merged: a key over the keyboard held for a second while its touch is cancelled, in each way
/// TouchCanceller has, and by the system's own gesture
final class CancelledTouchUITests: UITestCase {
    @MainActor
    private func held(_ way: String) {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTestScreen", "luaField", "-cancelTouch", way] + Self.reset
        app.launch()
        let field = app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        field.typeText("x")
        print("CANCELWAY \(way) from \(Date())")
        if way == "system" {
            // The home gesture begins on the key: up from the screen's foot over it
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.998))
                .press(
                    forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)),
                    withVelocity: .fast, thenHoldForDuration: 0.3)
        } else {
            app.buttons["("].press(forDuration: 1)
        }
        Thread.sleep(forTimeInterval: 1.5)
        app.activate()
        print("CANCELWAY \(way) to \(Date()), typed \(field.exists ? String(describing: field.value) : "no field")")
    }

    @MainActor func test1None() { held("none") }
    @MainActor func test2Recognizer() { held("recognizer") }
    @MainActor func test3Removed() { held("removed") }
    @MainActor func test4All() { held("all") }
    @MainActor func test5Window() { held("window") }
    @MainActor func test6Keyboard() { held("keyboard") }
    @MainActor func test7System() { held("system") }
    @MainActor func test8Leave() { held("leave") }
    @MainActor func test9Ask() { held("ask") }
}
