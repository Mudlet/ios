import XCTest

final class KeysProbeUITests: UITestCase {
    private let trace = URL(fileURLWithPath: "/tmp/keys-trace.log")

    @MainActor
    private func loop(
        _ name: String, _ arguments: [String], open: (XCUIApplication) -> Void,
        close: (XCUIApplication) -> Void = { $0.buttons["Cancel"].tap() }
    ) {
        let app = launch(arguments)
        let field = app.textFields["Name"]
        for i in 1...12 {
            try? Data().write(to: trace)
            open(app)
            let opened = field.waitForExistence(timeout: 5)
            close(app)
            let sent = Date().timeIntervalSince1970
            var tries = 1
            while !field.waitForNonExistence(timeout: 4), tries < 4 {
                close(app)
                tries += 1
            }
            let lines = ((try? String(contentsOf: trace, encoding: .utf8)) ?? "").split(separator: "\n").map { line in
                let parts = line.split(separator: " ")
                return String(format: "%.2f ", (Double(parts[0]) ?? 0) - sent) + parts.dropFirst().joined(separator: " ")
            }
            print("FOUND \(name) \(i): opened \(opened), closed after \(tries): \(lines.joined(separator: ", "))")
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
    func testByKeysThenCancel() throws { loop("keys", Self.lastingKeyboard, open: byKeys) }

    @MainActor
    func testByKeysThenEscape() throws {
        loop("keys, Esc", Self.lastingKeyboard, open: byKeys) { $0.pressKey(.escape) }
    }

    @MainActor
    func testByTapThenCancel() throws {
        loop("tap", Self.lastingKeyboard, open: { $0.buttons["Add a game"].firstMatch.tap() })
    }

    @MainActor
    func testByTapThenCancelWithoutAKeyboard() throws {
        loop("tap, no keyboard", [], open: { $0.buttons["Add a game"].firstMatch.tap() })
    }
}
