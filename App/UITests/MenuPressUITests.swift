import XCTest

/// Probe, never to merge: which menu a long press on a line brings up, of ten presses
final class MenuPressUITests: UITestCase {
    @MainActor func testFight() throws { try presses(["-uiTestScreen", "gameCaretTabFight"]) }
    @MainActor func testFightUnselectable() throws {
        try presses(["-probeSelection", "off", "-uiTestScreen", "gameCaretTabFight"])
    }
    @MainActor func testQuiet() throws { try presses(["-uiTestScreen", "gameCaretTabLong"]) }

    @MainActor
    private func presses(_ arguments: [String]) throws {
        continueAfterFailure = true
        let events = "/tmp/menu-events.txt"
        try? FileManager.default.removeItem(atPath: events)
        let app = launch(arguments)
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        XCTAssertTrue(console.waitForExistence(timeout: 60))
        var seen: [String] = []
        for round in 0..<10 {
            console.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.6)).press(forDuration: 1)
            let line = app.buttons["Copy line"]
            let own = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Copy'")).firstMatch
            var found = "none"
            for _ in 0..<6 {
                if line.exists { found = "line" } else if own.exists { found = "selection" }
                if found != "none" { break }
                Thread.sleep(forTimeInterval: 0.5)
            }
            let before = found == "line" ? line.frame : .zero
            Thread.sleep(forTimeInterval: 2)
            let after = found == "line" && line.exists ? line.frame : .zero
            seen.append("\(found) \(before.minY)>\(after.minY)")
            if found == "line", round % 2 == 0, line.isHittable {
                line.tap()
            } else {
                console.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.95)).tap()
            }
            _ = line.waitForNonExistence(timeout: 5)
            Thread.sleep(forTimeInterval: 1)
        }
        let told = (try? String(contentsOfFile: events, encoding: .utf8)) ?? "no events"
        XCTFail("MENUS \(arguments.last ?? ""): \(seen.joined(separator: ", ")) EVENTS \(told)")
    }
}
