import XCTest

/// First on a fresh simulator, as its name starts with A
final class AKeyboardProbeUITests: UITestCase {
    @MainActor
    private func up(_ app: XCUIApplication, tap: Bool = true) -> String {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        if tap { field.tap() }
        Thread.sleep(forTimeInterval: 2)
        let keyboard = app.keyboards.firstMatch
        return keyboard.exists && keyboard.frame.minY < app.frame.maxY - 150 ? "UP" : "down"
    }

    @MainActor
    func testKeys() {
        var log: [String] = []
        func note(_ s: String) { log.append(s); print("KBDPROBE \(Date()) \(s)") }
        for i in 0..<2 {
            let app = launch(Self.lastingKeyboard)
            note("\(i) lasting, tapped: \(up(app))")
            app.terminate()
        }
        var app = launch()
        note("let go, tapped: \(up(app))")
        app.searchFields.firstMatch.typeText("aard")
        note("let go, typed by XCTest: \(up(app, tap: false))")
        app.terminate()
        app = launch(Self.lastingKeyboard)
        note("lasting after XCTest typed: \(up(app))")
        app.pressKey("a")
        note("lasting, a key pressed: \(up(app, tap: false)) '\(app.searchFields.firstMatch.value ?? "")'")
        app.terminate()
        for i in 0..<3 {
            app = launch(Self.lastingKeyboard)
            note("\(i) lasting after that: \(up(app))")
            app.terminate()
            app = launch()
            note("\(i) let go after that: \(up(app))")
            app.terminate()
        }
        XCTFail("KBDPROBE " + log.joined(separator: "; "))
    }
}
