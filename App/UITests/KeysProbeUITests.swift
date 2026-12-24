import XCTest

final class KeysProbeUITests: UITestCase {
    @MainActor
    private func twoGames(_ arguments: [String]) -> XCUIApplication {
        let app = launch(Self.lastingKeyboard + arguments)
        for game in ["Abandoned Realms", "Achaea"] {
            app.tapUncovered(listedGame(app, game))
            XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
            backToList(app)
        }
        return app
    }

    @MainActor
    func testTheQuestionAsItIs() throws {
        let app = twoGames([])
        let confirm = app.buttons["Close game"]
        walk(.downArrow, to: "Abandoned Realms", in: app)
        app.pressKey(.delete)
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        for key in [XCUIKeyboardKey.downArrow, .tab, .upArrow] {
            guard confirm.exists else { break }
            app.pressKey(key)
            Thread.sleep(forTimeInterval: 1)
            screenshot(app, named: "question-\(key == .tab ? "tab" : key == .upArrow ? "up" : "down")")
            print("FOUND \(key.rawValue.unicodeScalars.map(\.value)) focus \(confirm.exists && confirm.hasFocus)")
            app.pressKey(.return)
            print("FOUND then Return closes: \(confirm.waitForNonExistence(timeout: 4))")
        }
        if confirm.exists {
            app.pressKey(.escape)
            print("FOUND Esc puts it away: \(confirm.waitForNonExistence(timeout: 4))")
        }
        print("FOUND game closed: \(app.buttons["Play Abandoned Realms"].waitForExistence(timeout: 5))")
        // What the keys reach once it is gone
        walk(.downArrow, to: "Find a game", in: app)
    }

    @MainActor
    func testTheQuestionAsAnAlert() throws {
        let app = twoGames(["-closeAlert", "YES"])
        let confirm = app.buttons["Close game"]
        walk(.downArrow, to: "Abandoned Realms", in: app)
        app.pressKey(.delete)
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        screenshot(app, named: "question-alert")
        app.pressKey(.escape)
        print("FOUND alert: Esc puts it away: \(confirm.waitForNonExistence(timeout: 4))")
        if confirm.exists { app.buttons["Cancel"].firstMatch.tap() }
        walk(.downArrow, to: "Abandoned Realms", in: app)
        app.pressKey(.delete)
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        app.pressKey(.return)
        print("FOUND alert: Return closes: \(confirm.waitForNonExistence(timeout: 4))")
        print("FOUND alert: game closed: \(app.buttons["Play Abandoned Realms"].waitForExistence(timeout: 5))")
    }

    @MainActor
    private func playTapped(_ arguments: [String], _ name: String) {
        let app = launch(Self.lastingKeyboard + arguments)
        app.tapUncovered(listedGame(app, "Achaea"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        let line = app.textFields["Command"]
        line.tap()
        app.pressKey("a")
        app.pressKey("b")
        print("FOUND \(name): before the list: \(String(describing: line.value))")
        backToList(app)
        app.pressKey("c")
        screenshot(app, named: "play-\(name)-list")
        app.buttons["Play Achaea"].tap()
        XCTAssertTrue(app.buttons["Play Achaea"].waitForNonExistence(timeout: 5))
        app.pressKey("d")
        screenshot(app, named: "play-\(name)-after")
        print("FOUND \(name): after Play: \(String(describing: line.value))")
    }

    @MainActor
    func testATapOnPlayAsActivate() throws { playTapped(["-playActivate", "YES"], "activate") }

    @MainActor
    func testATapOnPlayAsAutomatic() throws { playTapped([], "automatic") }
}
