import XCTest

/// A probe, never to merge: whether the caret keeps the keys it took, several times in one launch
final class CaretKeyProbeUITests: UITestCase {
    @MainActor
    func testFirst() { probe(0) }

    @MainActor
    func testSecond() { probe(1) }

    @MainActor
    private func probe(_ part: Int) {
        let screen = "gameCaretTab"
        continueAfterFailure = true
        var kept: [String: String] = [:]
        let ways = ["taker", "taker-point", "bridge"].flatMap { way in
            ["always", "once", "steady"].map { "\(way)-\($0)" }
        }
        for number in 0..<ways.count {
            let way = ways[part == 0 ? number : ways.count - 1 - number]
            let path = NSTemporaryDirectory() + "keyprobe-\(part)-\(number).txt"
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
            XCTContext.runActivity(named: "KEYPROBE \(part)\(number) \(way): \(log)") { _ in }
        }
        XCTFail("KEYPROBE total \(part): F where the field had the keys \(kept)")
    }
}
