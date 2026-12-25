import XCTest

/// Probe: what the audit says of the profile editor's low rows, asked over and over, at once after its text sizes and
/// after a pause
final class AuditProbeUITests: UITestCase {
    @MainActor
    private func element(_ query: XCUIElementQuery, _ text: String) -> XCUIElement {
        query.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    @MainActor
    private func places(_ rows: [XCUIElement]) -> String {
        rows.map { $0.exists ? "\($0.label.prefix(12))@\(Int($0.frame.minY))+\(Int($0.frame.height))" : "gone" }
            .joined(separator: " ")
    }

    @MainActor
    private func ask(_ app: XCUIApplication, rows: [XCUIElement], pause: Double, times: Int, name: String) {
        for turn in 0..<times {
            for (kind, type) in [("dynamic", XCUIAccessibilityAuditType.dynamicType), ("clipped", .textClipped)] {
                if pause > 0 { Thread.sleep(forTimeInterval: pause) }
                let before = places(rows)
                var found: [String] = []
                do {
                    try app.performAccessibilityAudit(for: type) { issue in
                        if issue.compactDescription.contains("partially") { return true }
                        let place = issue.element.map { "\($0.label.prefix(24)) \(Int($0.frame.minY))" } ?? "none"
                        found.append("\(issue.compactDescription.prefix(12)): \(place)")
                        return true
                    }
                } catch { found.append("ERROR \(error.localizedDescription)") }
                print("PROBE \(name) \(turn) \(kind) before[\(before)] after[\(places(rows))] found \(found)")
            }
        }
        // Only a failed run keeps its log
        XCTFail("PROBE \(name) is over")
    }

    @MainActor
    private func openGame() -> (XCUIApplication, [XCUIElement]) {
        let app = launch(["-uiTestScreen", "profileEditor"])
        XCTAssertTrue(app.textFields["Address"].waitForExistence(timeout: 30))
        let delete = app.buttons["Delete"]
        scrollTo(delete, in: app)
        XCTAssertTrue(app.buttons["Close game"].waitForExistence(timeout: 5))
        return (app, [element(Self.openProfileEditorsLowRows[0], in: app), delete])
    }

    @MainActor
    func testOpenGameAtOnce() {
        let (app, rows) = openGame()
        ask(app, rows: rows, pause: 0, times: 20, name: "open-at-once")
    }

    @MainActor
    func testOpenGameAfterAPause() {
        let (app, rows) = openGame()
        ask(app, rows: rows, pause: 3, times: 20, name: "open-pause")
    }

    @MainActor
    private func doubled() -> (XCUIApplication, [XCUIElement]) {
        let app = launch(Self.doubleLength)
        XCTAssertTrue(app.startBar.waitForExistence(timeout: 10))
        addAGame(app)
        let name = app.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        enter("Test Game", in: name)
        enter("fake.example", in: app.textFields.element(boundBy: 1))
        element(app.buttons, "Save").tap()
        let row = profileRow(app, "Test Game")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 1)
        element(app.buttons, "Edit").tap()
        let export = element(app.buttons, "Export to a file")
        scrollTo(export, in: app)
        let copy = app.buttons.matching(NSPredicate(format: "label IN {'Copy', 'Copy Copy'}")).firstMatch
        return (app, [copy, export])
    }

    @MainActor
    func testDoubleAtOnce() {
        let (app, rows) = doubled()
        ask(app, rows: rows, pause: 0, times: 20, name: "double-at-once")
    }

    @MainActor
    func testDoubleAfterAPause() {
        let (app, rows) = doubled()
        ask(app, rows: rows, pause: 3, times: 12, name: "double-pause")
    }
}
