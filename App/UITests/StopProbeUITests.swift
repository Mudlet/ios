import XCTest

final class StopProbeUITests: UITestCase {
    @MainActor private func run(_ how: String, every: Int, audits: Bool, times: Int, bare: Bool = false) throws {
        let app = launch(
            ["-stopProbe", "YES", "-stopProbeEvery", String(every)] + (bare ? ["-uiTestScreen", "bareToggle"] : []))
        if !bare {
            app.tapUncovered(listedGame(app, "Abandoned Realms"))
            XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
            app.buttons["Game"].tap()
            app.buttons["Game options"].tap()
        }
        let stop = app.switches.matching(
            NSPredicate(format: "label BEGINSWITH %@", bare ? "Bare switch" : "Emergency stop")).firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        var lost = 0
        for k in 0..<times {
            if audits { try app.performAccessibilityAudit { _ in true } }
            let was = stop.value as? String ?? "?"
            try? FileManager.default.removeItem(atPath: "/tmp/stop-probe.log")
            stop.switches.firstMatch.tap()
            let turned = expectation(for: NSPredicate(format: "value != %@", was), evaluatedWith: stop)
            let gone = XCTWaiter().wait(for: [turned], timeout: 4) != .completed
            if gone { lost += 1 }
            if gone || k < 2 {
                let said = (try? String(contentsOfFile: "/tmp/stop-probe.log", encoding: .utf8)) ?? "no log"
                for line in said.split(separator: "\n").prefix(60) { print("STOPLOG \(how) \(k) \(gone ? "LOST" : "went"): \(line)") }
            }
        }
        print("STOP \(how): \(lost) of \(times) taps did nothing")
        app.terminate()
    }
    @MainActor func testTheStopsTaps() throws {
        continueAfterFailure = true
        try run("lag every 20 ms", every: 20, audits: false, times: 40)
        try run("lag every 150 ms", every: 150, audits: false, times: 40)
        try run("still", every: 0, audits: false, times: 60)
        try run("still, audited", every: 0, audits: true, times: 45)
        XCTFail("the end: read the log")
    }
    @MainActor func testABareSwitchsTaps() throws {
        continueAfterFailure = true
        try run("bare, audited", every: 0, audits: true, times: 100, bare: true)
        XCTFail("the end: read the log")
    }
    @MainActor func testTheStopsTapsAudited() throws {
        continueAfterFailure = true
        try run("app, audited", every: 0, audits: true, times: 100)
        XCTFail("the end: read the log")
    }
}
