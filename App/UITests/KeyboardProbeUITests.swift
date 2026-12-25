import XCTest

final class KeyboardProbeUITests: UITestCase {
    // The on-screen keyboard's top, seen for two seconds after a tap on the start screen's search field
    @MainActor
    private func up(_ app: XCUIApplication) -> Bool {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        Thread.sleep(forTimeInterval: 1.5)
        let keyboard = app.keyboards.firstMatch
        return keyboard.exists && keyboard.frame.minY < app.frame.maxY - 150
    }

    @MainActor
    private func rounds(_ name: String, _ count: Int, before: (XCUIApplication) -> Void) {
        var results: [String] = []
        for i in 0..<count {
            let earlier = launch()
            before(earlier)
            earlier.terminate()
            let app = launch(Self.lastingKeyboard)
            let isUp = up(app)
            results.append(isUp ? "UP" : "down")
            print("KBDPROBE \(name) \(i) \(Date()) \(results.last!)")
            app.terminate()
        }
        XCTFail("KBDPROBE \(name): \(results.joined(separator: " "))")
    }

    @MainActor
    func testATyped() {
        rounds("typed", 14) { app in
            let field = app.searchFields.firstMatch
            field.tap()
            field.typeText("aard")
        }
    }

    @MainActor
    func testBPlain() { rounds("plain", 14) { app in _ = self.up(app) } }

    @MainActor
    func testCKey() { rounds("key", 12) { app in app.pressKey(.escape) } }
}
