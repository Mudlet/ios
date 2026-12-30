import XCTest

/// A probe, never to merge: which of the caret's line's menu's buttons the arrows and Tab come to
final class CaretKeyProbeUITests: UITestCase {
    @MainActor
    func testMenuKeys() {
        continueAfterFailure = true
        for lasting in [false, true] {
            let app = launch(["-uiTestScreen", "gameCaretTab"] + (lasting ? Self.lastingKeyboard : []))
            let field = app.textFields["Command"]
            guard field.waitForExistence(timeout: 60) else { continue }
            field.tap()
            app.pressKey(.tab)
            Thread.sleep(forTimeInterval: 3)
            app.pressKey(.return)
            let names = ["Copy line", "Share…", "Make a trigger from this line", "Search the text"]
            let up = app.buttons[names[0]].waitForExistence(timeout: 20)
            var seen = "up \(up)"
            for (key, name) in [
                (XCUIKeyboardKey.downArrow, "down"), (.downArrow, "down"), (.tab, "tab"), (.tab, "tab"),
            ] {
                app.pressKey(key)
                let there = app.buttons[names[0]].exists
                seen += "; \(name) up \(there) " + names.filter { app.buttons[$0].hasFocus }.joined(separator: ",")
            }
            XCTFail("MENUKEYS lasting \(lasting): \(seen)")
        }
    }

    /// Whether an alert that comes up over the caret, or over the line typed in, answers to the keyboard
    @MainActor
    func testAlertKeys() {
        continueAfterFailure = true
        for (lasting, caret) in [(false, true), (true, true), (true, false), (false, false)] {
            let app = launch(["-uiTestScreen", "gameCaretTabOffer"] + (lasting ? Self.lastingKeyboard : []))
            let field = app.textFields["Command"]
            guard field.waitForExistence(timeout: 60) else { continue }
            field.tap()
            Thread.sleep(forTimeInterval: 1)
            if caret { app.pressKey(.tab) }
            let alert = app.alerts.firstMatch
            var seen = "up \(alert.waitForExistence(timeout: 90))"
            Thread.sleep(forTimeInterval: 2)
            app.pressKey(.escape)
            seen += "; Escape closes it \(alert.waitForNonExistence(timeout: 10))"
            if alert.exists {
                app.pressKey(.return)
                seen += "; Return closes it \(alert.waitForNonExistence(timeout: 10))"
            }
            Thread.sleep(forTimeInterval: 2)
            app.pressKey("x")
            Thread.sleep(forTimeInterval: 2)
            seen += "; then x gives '\(field.value ?? "")'"
            XCTFail("ALERTKEYS lasting \(lasting) caret \(caret): \(seen)")
        }
    }

    /// Whether the line has the keys once an alert over the caret, or over the line, is closed by a tap
    @MainActor
    func testAlertTapped() {
        continueAfterFailure = true
        for caret in [true, false] {
            let app = launch(["-uiTestScreen", "gameCaretTabOffer"] + Self.lastingKeyboard)
            let field = app.textFields["Command"]
            guard field.waitForExistence(timeout: 60) else { continue }
            field.tap()
            Thread.sleep(forTimeInterval: 1)
            if caret { app.pressKey(.tab) }
            let alert = app.alerts.firstMatch
            var seen = "up \(alert.waitForExistence(timeout: 90))"
            Thread.sleep(forTimeInterval: 2)
            alert.buttons.element(boundBy: alert.buttons.count - 1).tap()
            seen += "; a tap closes it \(alert.waitForNonExistence(timeout: 10))"
            Thread.sleep(forTimeInterval: 3)
            seen += "; the line has the keys \(field.hasFocus)"
            app.pressKey("x")
            Thread.sleep(forTimeInterval: 2)
            XCTFail("ALERTTAP caret \(caret): \(seen); then x gives '\(field.value ?? "")'")
        }
    }

    /// Whether a click on the map beside the text gives it the arrows
    @MainActor
    func testClickOnTheMap() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        for caret in [false, true] {
            let app = launch(["-uiTestScreen", "gameCaretTabMap"] + Self.lastingKeyboard)
            let find = app.textFields["Find a room"]
            guard find.waitForExistence(timeout: 30) else { continue }
            let field = app.textFields["Command"]
            field.tap()
            Thread.sleep(forTimeInterval: 1)
            if caret { app.pressKey(.tab) }
            Thread.sleep(forTimeInterval: 3)
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: find.frame.midX, dy: app.frame.midY)).tap()
            Thread.sleep(forTimeInterval: 3)
            let follow = app.buttons["Centre the map on you"].firstMatch
            var seen = "follow \(follow.exists)"
            for _ in 0..<4 { app.pressKey(.downArrow) }
            seen += ", after arrows \(follow.waitForExistence(timeout: 5))"
            app.pressKey("x")
            Thread.sleep(forTimeInterval: 3)
            seen += "; then x gives '\(field.value ?? "")'"
            screenshot(app, named: "click-map-\(caret)")
            XCTFail("CLICKMAP caret \(caret): \(seen)")
        }
    }

    /// Whether the caret has the keys after another app
    @MainActor
    func testAwayAndBack() {
        continueAfterFailure = true
        for lasting in [true, false] {
            for caret in [false, true] {
                let app = launch(["-uiTestScreen", "gameCaretTab"] + (lasting ? Self.lastingKeyboard : []))
                let field = app.textFields["Command"]
                guard field.waitForExistence(timeout: 30) else { continue }
                field.tap()
                Thread.sleep(forTimeInterval: 1)
                if caret { app.pressKey(.tab) }
                Thread.sleep(forTimeInterval: 3)
                XCUIDevice.shared.press(.home)
                Thread.sleep(forTimeInterval: 5)
                app.activate()
                Thread.sleep(forTimeInterval: 5)
                let has = NSPredicate(format: "hasKeyboardFocus == true").evaluate(with: field)
                var seen = "line has the keys \(has)"
                if caret {
                    app.pressKey(.return)
                    let menu = app.buttons["Copy line"].waitForExistence(timeout: 10)
                    seen += ", Return opens the menu \(menu)"
                    if menu { app.pressKey(.escape) }
                    Thread.sleep(forTimeInterval: 2)
                }
                app.pressKey("x")
                Thread.sleep(forTimeInterval: 3)
                XCTFail("AWAY lasting \(lasting) caret \(caret): \(seen); then x gives '\(field.value ?? "")'")
            }
        }
    }
}
