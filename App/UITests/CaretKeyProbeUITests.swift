import XCTest

/// A probe, never to merge: whether the caret keeps the keys it took, several times in one launch
final class CaretKeyProbeUITests: UITestCase {
    @MainActor
    func testLong() { probe("gameCaretTabLong") }

    @MainActor
    func testShort() { probe("gameCaretTab") }

    @MainActor
    private func probe(_ screen: String) {
        continueAfterFailure = true
        var kept: [String: String] = [:]
        for number in 0..<9 {
            let way = ["ten", "sixty", "handed"][number % 3]
            let path = NSTemporaryDirectory() + "keyprobe-\(screen)-\(number).txt"
            try? FileManager.default.removeItem(atPath: path)
            let app = launch(
                ["-uiTestScreen", screen, "-keyProbe", path, "-caretWay", way] + Self.lastingKeyboard)
            let field = app.textFields["Command"]
            guard field.waitForExistence(timeout: 60) else { continue }
            field.tap()
            for _ in 0..<3 {
                app.pressKey(.tab)
                Thread.sleep(forTimeInterval: 4)
                let has = NSPredicate(format: "hasKeyboardFocus == true").evaluate(with: field)
                kept[way, default: ""] += has ? "F" : "-"
                if !has { app.pressKey(.tab) }
                Thread.sleep(forTimeInterval: 2)
            }
            let log = (try? String(contentsOfFile: path, encoding: .utf8)) ?? "no file"
            XCTContext.runActivity(named: "KEYPROBE \(number) \(way) \(screen): \(log)") { _ in }
        }
        XCTFail("KEYPROBE total \(screen): F where the field had the keys \(kept)")
    }
}
