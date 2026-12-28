import XCTest

/// Probe, never to merge: whether a tap where a line's menu shows Copy line lands, and the menu's views
final class MenuPressUITests: UITestCase {
    @MainActor func testFight() throws { try press("gameCaretTabFight") }
    @MainActor func testQuiet() throws { try press("gameCaretTabLong") }

    @MainActor
    private func press(_ screen: String) throws {
        continueAfterFailure = true
        let events = "/tmp/menu-events.txt"
        try? FileManager.default.removeItem(atPath: events)
        let app = launch(["-uiTestScreen", screen])
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        XCTAssertTrue(console.waitForExistence(timeout: 60))
        var seen: [String] = []
        for round in 0..<4 {
            console.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.6)).press(forDuration: 1)
            Thread.sleep(forTimeInterval: 4)
            let line = app.buttons["Copy line"]
            seen.append("\(round) menu \(line.exists) \(line.exists ? "\(line.frame)" : "")")
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "menu-\(screen)-\(round)"
            shot.lifetime = .keepAlways
            add(shot)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.43, dy: 0.362)).tap()
            Thread.sleep(forTimeInterval: 2)
            seen.append("after the tap \(line.exists)")
            let copied = UIPasteboard.general.string ?? "nothing"
            seen.append("copied \(copied)")
            Thread.sleep(forTimeInterval: 1)
        }
        let told = (try? String(contentsOfFile: events, encoding: .utf8)) ?? "no events"
        XCTFail("MENUS \(screen): \(seen.joined(separator: ", ")) EVENTS \(told)")
    }
}
