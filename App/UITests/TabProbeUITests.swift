import XCTest

/// A probe, never to be merged: where Tab, the arrows and Escape take the keyboard's focus on an iPad, on the start
/// screen, in a plain list SwiftUI searches, and in Apple's Settings
final class TabProbeUITests: UITestCase {
    @MainActor
    private func say(_ app: XCUIApplication, _ place: String, _ after: String) {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true"))
            .allElementsBoundByIndex.map { "\($0.elementType.rawValue) \($0.label.prefix(30))" }
        let field = app.searchFields.firstMatch
        let value = field.exists ? (field.value as? String ?? "nil").debugDescription : "no field"
        print(
            "TABPROBE \(place), after \(after): focus \(focused), field \(value), keyboard \(app.keyboards.count), "
                + "search \(field.exists && field.hasFocus)")
    }

    @MainActor
    private func walk(_ app: XCUIApplication, _ place: String) {
        say(app, place, "nothing")
        for turn in 1...10 {
            app.pressKey(.tab)
            say(app, place, "Tab \(turn)")
        }
        for turn in 1...3 {
            app.pressKey(.tab, modifierFlags: .shift)
            say(app, place, "Shift-Tab \(turn)")
        }
        screenshot(app, named: "tab-\(place)-walked")
        // In the field, as a player who taps it and types
        app.searchFields.firstMatch.tap()
        say(app, place, "a tap on the field")
        app.typeText("a")
        say(app, place, "a letter")
        app.pressKey(.tab)
        say(app, place, "Tab in the field")
        app.pressKey(.tab)
        say(app, place, "Tab again")
        screenshot(app, named: "tab-\(place)-field")
        app.searchFields.firstMatch.tap()
        app.pressKey(.downArrow)
        say(app, place, "Down in the field")
        app.pressKey(.downArrow)
        say(app, place, "Down again")
        app.searchFields.firstMatch.tap()
        app.pressKey(.escape)
        say(app, place, "Escape in the field")
        app.pressKey(.tab)
        say(app, place, "Tab after Escape")
        app.pressKey(.downArrow)
        say(app, place, "Down after that")
    }

    @MainActor
    func testStartScreen() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        walk(launch(), "start")
    }

    @MainActor
    func testPlain() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        walk(launch(["-uiTestScreen", "plainSearch"]), "plain")
    }

    @MainActor
    func testSettings() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        app.launch()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 30))
        walk(app, "settings")
    }
}
