import XCTest

/// A probe, never to merge: how many times one short press runs a binding in a fight, and what tells a late repeat
final class BindingProbeUITests: UITestCase {
    @MainActor func testAShortPressInAFight() throws { try count("fight", presses: 90, quiet: false) }
    @MainActor func testAShortPressInAQuietGame() throws { try count("quiet", presses: 25, quiet: true) }

    @MainActor
    private func count(_ name: String, presses: Int, quiet: Bool) throws {
        continueAfterFailure = true
        let path = NSTemporaryDirectory() + "binding-\(name)-\(UUID().uuidString).txt"
        FileManager.default.createFile(atPath: path, contents: nil)
        let app = launch(
            ["-uiTestScreen", "gameBoundFight", "-bindingProbe", path, "-quietGame", quiet ? "YES" : "NO"]
                + Self.lastingKeyboard)
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        Thread.sleep(forTimeInterval: 2)
        let began = Date()
        var pressed = 0
        while pressed < presses, Date().timeIntervalSince(began) < 600 {
            mark("PRESS \(pressed)", in: path)
            app.pressKey(.upArrow)
            mark("PRESSED \(pressed)", in: path)
            // As a test's look at the screen, which slows the app
            _ = NSPredicate(format: "hasKeyboardFocus == true").evaluate(with: field)
            Thread.sleep(forTimeInterval: 0.6)
            pressed += 1
        }
        Thread.sleep(forTimeInterval: 3)
        for seconds in [1.0, 2.0] {
            mark("HOLD UP \(seconds)", in: path)
            app.holdKey(.upArrow, for: seconds)
            Thread.sleep(forTimeInterval: 3)
        }
        for seconds in [0.05, 2.0, 2.0] {
            mark("HOLD COMMAND R \(seconds)", in: path)
            app.holdReconnect(for: seconds)
            Thread.sleep(forTimeInterval: 3)
        }
        mark("END", in: path)
        let lines = ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "no file").split(separator: "\n")
        for (number, start) in stride(from: 0, to: lines.count, by: 40).enumerated() {
            let part = lines[start..<min(start + 40, lines.count)].joined(separator: "; ")
            XCTContext.runActivity(named: "BINDING \(name) \(number) \(part)") { _ in }
        }
        XCTFail(
            "BINDING done \(name): \(pressed) presses, \(lines.filter { $0.hasSuffix("BOUND") }.count) runs with the holds"
        )
    }

    private func mark(_ text: String, in path: String) {
        guard let file = FileHandle(forWritingAtPath: path) else { return }
        file.seekToEndOfFile()
        file.write(Data((String(format: "%.3f ", ProcessInfo.processInfo.systemUptime) + text + "\n").utf8))
        try? file.close()
    }
}
