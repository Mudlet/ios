import XCTest

/// A probe, never to be merged: how often a tap on a key over the keyboard types nothing, and after what
final class LostTapUITests: UITestCase {
    @MainActor
    private func luaField() -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTestScreen", "luaField"] + Self.reset
        app.launch()
        let field = app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        field.typeText("x")
        return (app, field)
    }

    /// Taps keys in turn, `turns` times a launch, for 13 minutes, and says what each turn typed of what it should have
    @MainActor
    private func tap(_ way: String, _ keys: [String], turns: Int) {
        let end = Date().addingTimeInterval(780)
        var taps = 0
        var lost = 0
        while Date() < end {
            let (app, field) = luaField()
            var had = field.value as? String ?? ""
            for _ in 0..<turns where Date() < end {
                let from = Date()
                for key in keys { app.buttons[key].tap() }
                taps += keys.count
                let has = field.value as? String ?? ""
                if has != had + keys.joined() {
                    lost += 1
                    print("LOSTTAP \(way): LOST, from \(from), \(has.dropFirst(had.count)) for \(keys.joined())")
                }
                had = has
            }
        }
        print("LOSTTAP \(way): \(lost) lost of \(taps) taps")
    }

    @MainActor
    func testAsTheTestDoes() { tap("as the test does", ["=", "{"], turns: 1) }

    @MainActor
    func testTheRowScrolledEachTime() { tap("scrolled each time", ["(", "~="], turns: 60) }

    @MainActor
    func testTheRowStill() { tap("the row still", ["(", ")"], turns: 60) }
}
