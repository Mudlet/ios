import XCTest

/// A probe, never to merge: the lines a second that a fight puts on screen while XCUITest looks at nothing
final class FightPaceProbeUITests: UITestCase {
    @MainActor
    func testThePace() throws {
        continueAfterFailure = true
        for number in 0..<6 {
            let lasting = number % 2 == 0
            let app = launch(["-uiTestScreen", "gameCaretTabFight"] + (lasting ? Self.lastingKeyboard : []))
            XCTAssertTrue(app.textFields["Command"].waitForExistence(timeout: 60))
            var told: [String] = []
            for pause in [1.0, 15.0, 1.0, 15.0] {
                let from = Date()
                let was = try newest(app)
                let mid = Date()
                Thread.sleep(forTimeInterval: pause)
                let now = try newest(app)
                told.append(
                    String(
                        format: "%.0f: %d lines in %.1f s, a look %.1f s", pause, now - was,
                        Date().timeIntervalSince(from), mid.timeIntervalSince(from)))
            }
            XCTContext.runActivity(named: "PACE \(number) lasting=\(lasting) \(told)") { _ in }
        }
        XCTFail("PACE done")
    }

    @MainActor
    private func newest(_ app: XCUIApplication) throws -> Int {
        var labels: [String] = []
        var left: [any XCUIElementSnapshot] = [try app.snapshot()]
        while let next = left.popLast() {
            labels.append(next.label)
            left += next.children
        }
        return labels.filter { $0.hasPrefix("Blow ") }.compactMap { Int($0.split(separator: " ")[1]) }.max() ?? -1
    }
}
