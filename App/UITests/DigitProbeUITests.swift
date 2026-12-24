import XCTest

final class DigitProbeUITests: UITestCase {
    private let trace = URL(fileURLWithPath: "/tmp/digit-trace.log")

    @MainActor
    private func listed(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    @MainActor
    private func two() -> XCUIApplication {
        let app = launch()
        XCTAssertTrue(listed(app, "Abandoned Realms").waitForExistence(timeout: 20))
        app.tapUncovered(listed(app, "Abandoned Realms"))
        XCTAssertTrue(app.buttons["Abandoned Realms, Connected, game 1 of 1"].waitForExistence(timeout: 10))
        backToList(app)
        let find = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Find a game'")).firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 10))
        find.tap()
        XCTAssertTrue(listed(app, "Achaea").waitForExistence(timeout: 10))
        app.tapUncovered(listed(app, "Achaea"))
        XCTAssertTrue(app.buttons["Achaea, Connected, game 2 of 2"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func press(_ digit: String, in app: XCUIApplication, for title: String, _ name: String) -> Bool {
        try? Data().write(to: trace)
        app.pressKey(digit, modifierFlags: .command)
        let came = app.buttons[title].waitForExistence(timeout: 5)
        let lines = ((try? String(contentsOf: trace, encoding: .utf8)) ?? "").split(separator: "\n").map {
            $0.split(separator: " ").dropFirst().joined(separator: " ")
        }
        print("FOUND \(name): \(came ? "came" : "LOST") \(lines.joined(separator: " "))")
        return came
    }

    /// The first after the second game is opened from Mudlet's list
    @MainActor
    private func first() {
        for i in 0..<5 {
            let app = two()
            _ = press("1", in: app, for: "Abandoned Realms, Connected, game 1 of 2", "first \(i)")
        }
    }

    @MainActor
    func testFirstA() throws { first() }

    @MainActor
    func testFirstB() throws { first() }

    /// After a tap on the other open game's row
    @MainActor
    func testFromMyGames() throws {
        let app = two()
        var came = 0
        for i in 0..<20 {
            backToList(app)
            let row = listed(app, "Abandoned Realms, Connected")
            guard row.waitForExistence(timeout: 10) else { print("FOUND row \(i): no row"); continue }
            app.tapUncovered(row)
            guard app.buttons["Abandoned Realms, Connected, game 1 of 2"].waitForExistence(timeout: 10) else {
                print("FOUND row \(i): not opened"); continue
            }
            if press("2", in: app, for: "Achaea, Connected, game 2 of 2", "row \(i)") { came += 1 } else {
                _ = press("2", in: app, for: "Achaea, Connected, game 2 of 2", "row \(i) again")
            }
        }
        print("FOUND row in all: \(came) of 20")
    }
}
