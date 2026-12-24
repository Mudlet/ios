import XCTest

/// main's own Cancel in Add a game, opened first after a launch by Command-N
final class KeysProbeUITests: UITestCase {
    @MainActor
    private func firsts(_ name: String, _ arguments: [String], open: (XCUIApplication) -> Void) {
        for i in 1...12 {
            let app = launch(arguments)
            let field = app.textFields["Name"]
            open(app)
            app.pressKey("n", modifierFlags: .command)
            let opened = field.waitForExistence(timeout: 8)
            var taps = 0
            while field.exists, taps < 4 {
                taps += 1
                app.buttons["Cancel"].tap()
                _ = field.waitForNonExistence(timeout: 4)
            }
            print("FOUND \(name) \(i): opened \(opened), closed after \(taps)")
            app.terminate()
        }
    }

    @MainActor
    func testFromTheSearch() throws {
        firsts("lasting, from the search", Self.lastingKeyboard) { $0.searchFields.firstMatch.tap() }
    }

    @MainActor
    func testFromTheList() throws { firsts("lasting, from the list", Self.lastingKeyboard) { _ in } }

    @MainActor
    func testFromTheSearchPassing() throws {
        firsts("passing, from the search", []) { $0.searchFields.firstMatch.tap() }
    }
}
