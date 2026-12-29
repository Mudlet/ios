import XCTest

/// A probe, never to merge: whether the caret takes the keys from the input line, by how the keyboard is attached
final class CaretKeyProbeUITests: UITestCase {
    @MainActor
    func testTheFirstTab() throws {
        continueAfterFailure = true
        var kept: [String: Int] = [:]
        for number in 0..<24 {
            let way = ["lasting", "lasting, F19 first", "woken"][number % 3]
            let screen = number % 6 < 3 ? "gameCaretTabLong" : "gameCaretTab"
            let path = NSTemporaryDirectory() + "keyprobe-\(number).txt"
            let app = launch(
                ["-uiTestScreen", screen, "-keyProbe", path] + (way == "woken" ? [] : Self.lastingKeyboard))
            let field = app.textFields["Command"]
            guard field.waitForExistence(timeout: 30) else {
                XCTContext.runActivity(named: "KEYPROBE \(number) no field") { _ in }
                continue
            }
            field.tap()
            if way == "lasting, F19 first" {
                app.typeKey(XCUIKeyboardKey.F19, modifierFlags: .control)
                Thread.sleep(forTimeInterval: 0.5)
            }
            app.pressKey(.tab)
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
        XCTFail("KEYPROBE total: the field kept the keys \(kept) of 4 each")
    }
}
