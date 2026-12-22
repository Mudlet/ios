import XCTest

/// An item's Lua as it is typed: a new line is indented where the cursor is, and the keys over the keyboard type
final class LuaFieldUITests: UITestCase {
    @MainActor
    private func luaField() -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTestScreen", "luaField"] + Self.reset
        app.launch()
        let field = app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        return (app, field)
    }

    /// Each in its own call, so the indent a Return makes has come before what is typed after it
    @MainActor
    private func type(_ parts: [String], in field: XCUIElement) {
        for part in parts { field.typeText(part) }
    }

    @MainActor
    func testReturnAfterAnIndentedLineIndentsTheNewOneAsMuch() throws {
        let (_, field) = luaField()
        type(["  x = 1", "\n", "y"], in: field)
        XCTAssertEqual(field.value as? String, "  x = 1\n  y")
    }

    @MainActor
    func testReturnAfterALineThatOpensABlockIndentsTheNewOneAStepDeeper() throws {
        let (_, field) = luaField()
        type(["if x then", "\n", "y"], in: field)
        XCTAssertEqual(field.value as? String, "if x then\n  y")
    }

    /// Return at the end of a line with another after it makes text that a new line after the next would make too:
    /// only the cursor says which it was
    @MainActor
    func testReturnAtTheEndOfALineBeforeAnotherIndentsWhereTheCursorIs() throws {
        let (app, field) = luaField()
        type(["  x", "\n", "y"], in: field)
        // Back over "y", the indent and the line's end, to the end of "  x"
        for _ in 0..<4 { app.typeKey(.leftArrow, modifierFlags: []) }
        type(["\n", "z"], in: field)
        XCTAssertEqual(field.value as? String, "  x\n  z\n  y")
    }

    @MainActor
    func testTheKeysOverTheKeyboardTypeWhatLuaUsesMost() throws {
        let (app, field) = luaField()
        field.typeText("x")
        app.buttons["="].tap()
        app.buttons["{"].tap()
        XCTAssertEqual(field.value as? String, "x={")
        field.typeText("\nsendA")
        XCTAssertEqual(field.value as? String, "x={\n  sendA")
        let function = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'sendAll('")).firstMatch
        XCTAssertTrue(function.waitForExistence(timeout: 5), "Mudlet's functions for the name being typed")
        screenshot(app, named: "lua-field")
        function.tap()
        XCTAssertEqual(field.value as? String, "x={\n  sendAll(")
    }
}
