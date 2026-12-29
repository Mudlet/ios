import XCTest

/// A probe, never to merge: whether the caret takes the keys from the input line, by how the keyboard is attached
final class CaretKeyProbeUITests: UITestCase {
    @MainActor
    func testTheFirstTab() throws {
        continueAfterFailure = true
        var kept: [String: Int] = [:]
        for number in 0..<18 {
            let way = ["main", "once", "onceKept", "fresh", "freshMain", "responder"][number % 6]
            let screen = "gameCaretTab"
            let path = NSTemporaryDirectory() + "keyprobe-\(number).txt"
            let app = launch(
                ["-uiTestScreen", screen, "-keyProbe", path, "-keyboardMode", "once", "-caretWay", way, "-UIFocusLoggingEnabled", "YES"] + Self.lastingKeyboard)
            let field = app.textFields["Command"]
            guard field.waitForExistence(timeout: 30) else {
                XCTContext.runActivity(named: "KEYPROBE \(number) no field") { _ in }
                continue
            }
            field.tap()
            Thread.sleep(forTimeInterval: 1)
            app.pressKey(.tab)
            Thread.sleep(forTimeInterval: 0.5)
            app.pressKey(.upArrow)
            var looks: [String] = []
            for _ in 0..<6 {
                let has = NSPredicate(format: "hasKeyboardFocus == true").evaluate(with: field)
                looks.append(has ? "F" : "-")
                Thread.sleep(forTimeInterval: 0.7)
            }
            let log = (try? String(contentsOfFile: path, encoding: .utf8)) ?? "no file"
            if looks.last == "F" { kept[way + " " + screen, default: 0] += 1 }
            XCTContext.runActivity(named: "KEYPROBE \(number) \(way) \(screen) field \(looks.joined()): \(log)") { _ in }
        }
        XCTFail("KEYPROBE total: the field kept the keys \(kept) of 3 each")
    }
}
