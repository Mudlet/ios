import XCTest

final class KeysProbeUITests: UITestCase {
    private let trace = URL(fileURLWithPath: "/tmp/keys-trace.log")

    @MainActor
    private func open(_ arguments: [String] = [], _ way: (XCUIApplication) -> Void) -> XCUIApplication {
        try? Data().write(to: trace)
        let app = launch(Self.lastingKeyboard + arguments)
        way(app)
        return app
    }

    @MainActor
    private func byKeys(_ app: XCUIApplication) {
        walk(.downArrow, to: "3Kingdoms", in: app)
        app.pressKey(.upArrow)
        app.pressKey(.leftArrow)
        app.pressKey(.return)
    }

    @MainActor
    private func report(_ name: String, _ app: XCUIApplication, close: (XCUIApplication) -> Void) {
        let field = app.textFields["Name"]
        print("FOUND \(name): opened \(field.waitForExistence(timeout: 5))")
        close(app)
        print("FOUND \(name): closed \(field.waitForNonExistence(timeout: 5))")
        if field.exists {
            close(app)
            print("FOUND \(name): closed at the second \(field.waitForNonExistence(timeout: 5))")
        }
        for line in ((try? String(contentsOf: trace, encoding: .utf8)) ?? "no trace").split(separator: "\n") {
            print("FOUND \(name):    \(line)")
        }
    }

    @MainActor
    func testKeysThenCancel() throws {
        report("keys", open { byKeys($0) }) { $0.buttons["Cancel"].tap() }
    }

    @MainActor
    func testKeysThenEscape() throws {
        report("keys-escape", open { byKeys($0) }) { $0.pressKey(.escape) }
    }

    @MainActor
    func testKeysLeftToTheButton() throws {
        report("button", open(["-pressByButton", "YES"]) { byKeys($0) }) { $0.buttons["Cancel"].tap() }
    }

    @MainActor
    func testTap() throws {
        report("tap", open { $0.buttons["Add a game"].firstMatch.tap() }) { $0.buttons["Cancel"].tap() }
    }

    @MainActor
    func testTapWithTheSearchFocused() throws {
        report(
            "search",
            open {
                $0.searchFields.firstMatch.tap()
                $0.buttons["Add a game"].firstMatch.tap()
            }
        ) { $0.buttons["Cancel"].tap() }
    }
}
