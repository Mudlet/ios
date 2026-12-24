import XCTest

final class RowEndUITests: UITestCase {
    @MainActor
    private func ends(_ name: String, _ arguments: [String]) {
        let app = launch(arguments)
        let about = app.buttons["About Abandoned Realms"]
        for (place, x, dy) in [("below", 0.5, 65.0), ("margin", 1.0, 13.0)] {
            about.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0))
                .withOffset(CGVector(dx: x == 1 ? 9 : 0, dy: dy)).tap()
            let close = app.buttons["Close"]
            let shown = close.waitForExistence(timeout: 5)
            print("FOUND \(name) info \(place): details \(shown)")
            if shown {
                close.tap()
                _ = close.waitForNonExistence(timeout: 5)
            } else if !about.exists {
                print("FOUND \(name) info \(place): opened the game")
                return
            }
        }
        for game in ["Abandoned Realms", "Achaea"] {
            app.tapUncovered(listedGame(app, game))
            XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
            backToList(app)
        }
        let button = app.buttons["Close Abandoned Realms"]
        let confirm = app.buttons["Close game"]
        for (place, x, y, dx, dy) in [
            ("margin", 1.0, 0.5, 8.0, 0.0), ("under", 0.5, 1.0, 0, 6), ("between", 0, 0.5, -5, 0),
        ] {
            button.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).withOffset(CGVector(dx: dx, dy: dy)).tap()
            let asked = confirm.waitForExistence(timeout: 4)
            let edits = app.textFields["Address"].exists
            print("FOUND \(name) close \(place): asks \(asked) edits \(edits) \(button.exists)")
            screenshot(app, named: "\(name)-\(place)")
            guard asked else { return }
            // Beside the question, which puts it away
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
            if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() }
            _ = confirm.waitForNonExistence(timeout: 4)
        }
    }

    @MainActor
    func testWithSwiftUI() throws { ends("swiftui", []) }

    @MainActor
    func testWithUIKit() throws { ends("uikit", ["-rowEndKit", "YES"]) }
}
