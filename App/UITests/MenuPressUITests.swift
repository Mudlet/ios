import XCTest

/// Probe, never to merge: which menu a long press on a line brings up, of ten presses
final class MenuPressUITests: UITestCase {
    @MainActor func testFightWithSelection() throws { try presses(["-uiTestScreen", "gameCaretTabFight"]) }
    @MainActor func testFightWithoutSelection() throws {
        try presses(["-uiTestScreen", "gameCaretTabFight", "-noSelection", "YES"])
    }
    @MainActor func testQuietWithSelection() throws { try presses(["-uiTestScreen", "gameCaretTabLong"]) }
    @MainActor func testQuietWithoutSelection() throws {
        try presses(["-uiTestScreen", "gameCaretTabLong", "-noSelection", "YES"])
    }

    @MainActor
    private func presses(_ arguments: [String]) throws {
        let app = launch(arguments)
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        XCTAssertTrue(console.waitForExistence(timeout: 60))
        var seen: [String] = []
        for _ in 0..<10 {
            console.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.6)).press(forDuration: 1)
            let line = app.buttons["Copy line"]
            let own = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Copy'")).firstMatch
            var found = "none"
            for _ in 0..<6 {
                if line.exists { found = "line" } else if own.exists { found = "selection" }
                if found != "none" { break }
                Thread.sleep(forTimeInterval: 0.5)
            }
            seen.append(found)
            if found == "line" {
                line.tap()
                _ = line.waitForNonExistence(timeout: 5)
            } else {
                console.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.2)).tap()
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        // Always fails, for the log to have what was seen
        XCTFail("MENUS \(arguments.dropFirst().joined(separator: " ")): \(seen.joined(separator: " "))")
    }
}
