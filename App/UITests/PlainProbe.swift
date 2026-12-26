import XCTest

/// A probe, never to be merged: whether a Command key pressed at once after a key pressed alone is lost
final class PlainProbe: UITestCase {
    private static let path = "/tmp/mudlet-key-probe.log"

    private static func say(_ text: String) {
        print(String(format: "PAIR %.3f %@", Date().timeIntervalSince1970, text))
    }

    @MainActor
    private func press() {
        continueAfterFailure = true
        let end = Date().addingTimeInterval(480)
        while Date() < end {
            let app = launch(["-uiTestScreen", "game", "-keyProbe", "YES"])
            let line = app.textFields["Command"]
            guard line.waitForExistence(timeout: 30) else {
                Self.say("no line")
                continue
            }
            line.tap()
            for press in 0..<20 where Date() < end.addingTimeInterval(60) {
                // At once, as GameSwitcherUITests.openFromTheLine, and a little after
                let pause = Double(press % 5) * 0.1
                Self.say("PRESS mended \(press)")
                app.pressKey("a")
                if pause > 0 { Thread.sleep(forTimeInterval: pause) }
                app.pressKey("j", modifierFlags: .command)
            }
            Thread.sleep(forTimeInterval: 2)
            Self.say("LINE \(line.value as? String ?? "")")
            for entry in ((try? String(contentsOfFile: Self.path, encoding: .utf8)) ?? "").split(separator: "\n")
            where entry.contains("down") || entry.contains("now UIKit") || entry.contains("start") {
                print("PAIR   \(entry)")
            }
            app.terminate()
        }
        XCTFail("a probe, failed to keep its log")
    }

    @MainActor func testA() { press() }
    @MainActor func testB() { press() }
}
