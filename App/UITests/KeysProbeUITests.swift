import XCTest

final class KeysProbeUITests: UITestCase {
    private let trace = URL(fileURLWithPath: "/tmp/keys-trace.log")

    /// Launched anew each time
    @MainActor
    private func firsts(
        _ name: String, _ arguments: [String] = [], wait: Double = 0, times: Int = 4, open: (XCUIApplication) -> Void
    ) {
        for i in 1...times {
            let app = launch(Self.lastingKeyboard + arguments)
            let field = app.textFields["Name"]
            try? Data().write(to: trace)
            open(app)
            let opened = field.waitForExistence(timeout: 8)
            Thread.sleep(forTimeInterval: wait)
            var sent = [Date().timeIntervalSince1970]
            app.buttons["Cancel"].tap()
            while !field.waitForNonExistence(timeout: 4), sent.count < 4 {
                sent.append(Date().timeIntervalSince1970)
                app.buttons["Cancel"].tap()
            }
            let lines = ((try? String(contentsOf: trace, encoding: .utf8)) ?? "").split(separator: "\n").map { line in
                let parts = line.split(separator: " ")
                return String(format: "%.2f ", (Double(parts[0]) ?? 0) - sent[0])
                    + parts.dropFirst().joined(separator: " ")
            }
            print("FOUND \(name) \(i): opened \(opened), closed after \(sent.count)")
            for line in lines { print("TRACE \(name) \(i): \(line)") }
            app.terminate()
        }
    }

    @MainActor
    private func byKeys(_ app: XCUIApplication) {
        walk(.downArrow, to: "3Kingdoms", in: app)
        app.pressKey(.upArrow)
        app.pressKey(.leftArrow)
        app.pressKey(.return)
    }

    @MainActor
    func testAsItIs() throws { firsts("fixed", times: 12, open: byKeys) }

    @MainActor
    func testWaiting() throws { firsts("waiting", wait: 6, open: byKeys) }

    @MainActor
    func testResigning() throws { firsts("resigning", ["-resignFirst", "YES"], open: byKeys) }

    @MainActor
    func testSearchThenTap() throws {
        firsts("search and tap") {
            $0.searchFields.firstMatch.tap()
            $0.pressKey(.downArrow)
            $0.buttons["Add a game"].firstMatch.tap()
        }
    }

    /// The player's own list, which has no search and whose Add a game is a row of the list's own style
    @MainActor
    func testARowWithoutASearch() throws {
        firsts("row") { app in
            app.tapUncovered(listedGame(app, "Abandoned Realms"))
            XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
            backToList(app)
            walk(.downArrow, to: "Add a game", in: app)
            app.pressKey(.return)
        }
    }
}
