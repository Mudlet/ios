import XCTest

/// Probe, not to merge: how often the app ends as a name is sent and the password's field takes the line's place
final class CrashCountUITests: UITestCase {
    @MainActor
    private func count(_ screen: String, _ arguments: [String], times: Int = 15) {
        continueAfterFailure = true
        var ended = 0
        for time in 1...times {
            let app = launch(["-uiTestScreen", screen] + arguments)
            let line = app.textFields["Command"]
            guard line.waitForExistence(timeout: 30) else {
                print("walk: \(screen) \(time) no line")
                continue
            }
            line.tap()
            app.pressKey("x")
            waitForText("x", in: line)
            app.pressKey(.return)
            Thread.sleep(forTimeInterval: 4)
            let gone = app.state != .runningForeground
            if gone { ended += 1 }
            print("walk: \(screen) \(arguments) \(time) ended \(gone)")
            app.terminate()
        }
        print("walk: TOTAL \(screen) \(arguments) \(ended) of \(times)")
        XCTAssertEqual(ended, 0)
    }

    @MainActor func testAPassword() { count("game", Self.lastingKeyboard) }
    @MainActor func testBCertificate() { count("gameRefusedCertificateAsTyped", Self.lastingKeyboard) }
}
