import XCTest

/// A probe, never to be merged: how often a tap on a listed game is lost on an iPad after a long look, and, to know
/// that the probe sees one, cancels made on purpose
final class TapProbeUITests: UITestCase {
    @MainActor
    func test0Forced() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        // In the app: UIKit told to cancel every touch while the finger is down
        print("TAPPROBE forced in the app, from \(Date())")
        var app = launch(["-tapProbeForce", "app"])
        var row = listedGame(app, "Abandoned Realms")
        row.press(forDuration: 1)
        print("TAPPROBE forced in the app: \(app.navigationBars["Abandoned Realms"].exists ? "opened" : "LOST")")
        // By iOS: its own gesture from the screen's bottom edge, then its top, takes the touch from the app
        for (from, to) in [(0.999, 0.4), (0.001, 0.6)] {
            print("TAPPROBE forced by iOS from \(from), at \(Date())")
            app = launch(["-tapProbeForce", "system"])
            row = listedGame(app, "Abandoned Realms")
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
            start.press(
                forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
            print("TAPPROBE forced by iOS from \(from): the app is \(app.state.rawValue)")
        }
        // The list's own scroll, which takes the touch from the row in the app
        print("TAPPROBE a scroll, at \(Date())")
        app = launch(["-tapProbeForce", "scroll"])
        row = listedGame(app, "Abandoned Realms")
        row.press(forDuration: 0.05, thenDragTo: app.navigationBars.firstMatch)
    }

    /// As the tests that lost one: the row looked for as they do, half a minute of the tree's questions, then the tap.
    /// Thirteen a test, as CI ends one after 15 minutes
    @MainActor
    private func look() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        var lost = 0
        for turn in 1...13 {
            let app = launch()
            XCTAssertTrue(app.startBar.waitForExistence(timeout: 10))
            let row = listedGame(app, "Abandoned Realms")
            let from = Date()
            row.tap()
            let opened = app.navigationBars["Abandoned Realms"].waitForExistence(timeout: 8)
            if !opened { lost += 1 }
            print("TAPPROBE \(turn): \(opened ? "opened" : "LOST") tapped from \(from)")
        }
        print("TAPPROBE in all: \(lost) lost of 13")
    }

    @MainActor func testA() throws { try look() }
    @MainActor func testB() throws { try look() }
    @MainActor func testC() throws { try look() }
    @MainActor func testD() throws { try look() }
    @MainActor func testE() throws { try look() }
    @MainActor func testF() throws { try look() }
    @MainActor func testG() throws { try look() }
}
