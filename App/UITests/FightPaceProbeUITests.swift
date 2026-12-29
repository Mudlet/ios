import XCTest

/// A probe, never to merge: the lines a second that a fight brings, by turns as on main and as on this branch
final class FightPaceProbeUITests: UITestCase {
    @MainActor
    func testThePaceFollowed() throws { try pace(back: false) }

    @MainActor
    func testThePaceScrolledBack() throws { try pace(back: true) }

    @MainActor
    private func pace(back: Bool) throws {
        continueAfterFailure = true
        for number in 0..<10 {
            let main = [true, false, false, true][number % 4]
            let app = launch(
                ["-uiTestScreen", "gameCaretTabFight", "-paceMain", main ? "YES" : "NO"] + Self.lastingKeyboard)
            XCTAssertTrue(app.textFields["Command"].waitForExistence(timeout: 60))
            if back {
                app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch.swipeDown()
            }
            let from = Date()
            let was = try newest(app, back: back)
            Thread.sleep(forTimeInterval: 20)
            let mid = Date()
            let now = try newest(app, back: back)
            let told = String(
                format: "%d lines in %.1f s, a look %.1f s", now - was, Date().timeIntervalSince(from),
                Date().timeIntervalSince(mid))
            XCTContext.runActivity(named: "PACE \(number) \(back ? "back" : "followed") \(main ? "main" : "506") \(told)") {
                _ in
            }
        }
        XCTFail("PACE done")
    }

    /// The newest line on screen, or scrolled back how many the button says have come
    @MainActor
    private func newest(_ app: XCUIApplication, back: Bool) throws -> Int {
        var labels: [String] = []
        var left: [any XCUIElementSnapshot] = [try app.snapshot()]
        while let next = left.popLast() {
            labels.append(next.label)
            left += next.children
        }
        if back {
            return labels.filter { $0.hasSuffix("new lines") }.compactMap {
                Int($0.filter(\.isNumber))
            }.max() ?? -1
        }
        return labels.filter { $0.hasPrefix("Blow ") }.compactMap { Int($0.split(separator: " ")[1]) }.max() ?? -1
    }
}
