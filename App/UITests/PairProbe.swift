import XCTest

/// A probe, never to be merged: whether a Command key pressed soon after another is lost as the first one's keyboard goes
final class PairProbe: UITestCase {
    private static let path = "/tmp/mudlet-key-probe.log"

    private static func say(_ text: String) {
        print(String(format: "PAIR %.3f %@", Date().timeIntervalSince1970, text))
    }

    @MainActor
    private func compare(_ part: Int) {
        continueAfterFailure = true
        let end = Date().addingTimeInterval(600)
        var turn = part
        while Date() < end {
            let mended = turn % 2 == 0
            turn += 1
            let app = launch(["-uiTestScreen", "game", "-keyProbe", "YES"])
            let line = app.textFields["Command"]
            guard line.waitForExistence(timeout: 30) else {
                Self.say("no line")
                continue
            }
            line.tap()
            line.typeText("w")
            for press in 0..<33 where Date() < end.addingTimeInterval(60) {
                // The first starts the pairs, and the pause before each sweeps the second in which the keyboard goes
                Thread.sleep(forTimeInterval: Double(press % 11) * 0.1)
                Self.say("PRESS \(mended ? "mended" : "main") \(press)")
                if mended {
                    app.pressKey("j", modifierFlags: .command)
                } else {
                    app.typeKey(.F19, modifierFlags: .control)
                    Thread.sleep(forTimeInterval: 0.5)
                    app.typeKey("j", modifierFlags: .command)
                }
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

    @MainActor func testA() { compare(0) }
    @MainActor func testB() { compare(1) }
}
