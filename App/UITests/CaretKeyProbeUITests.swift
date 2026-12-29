import XCTest

/// A probe, never to merge: whether the caret takes the keys from the input line, by how the keyboard is attached
final class CaretKeyProbeUITests: UITestCase {
    @MainActor
    func testTheFirstTab() throws {
        continueAfterFailure = true
        var kept: [String: Int] = [:]
        for number in 0..<0 {
            let way = ["bridge", "bridgeRequest", "bridgeWait", "plain", "hosting", "bridgeItem"][number % 6]
            let screen = "gameCaretTab"
            let path = NSTemporaryDirectory() + "keyprobe-\(number).txt"
            let app = launch(
                ["-uiTestScreen", screen, "-keyProbe", path, "-keyboardMode", "once", "-caretWay", way] + Self.lastingKeyboard)
            let field = app.textFields["Command"]
            guard field.waitForExistence(timeout: 30) else {
                XCTContext.runActivity(named: "KEYPROBE \(number) no field") { _ in }
                continue
            }
            field.tap()
            Thread.sleep(forTimeInterval: 1)
            app.pressKey(.tab)
            var looks: [String] = []
            for _ in 0..<6 {
                guard app.state == .runningForeground else {
                    looks.append("X")
                    continue
                }
                let has = NSPredicate(format: "hasKeyboardFocus == true").evaluate(with: field)
                looks.append(has ? "F" : "-")
                Thread.sleep(forTimeInterval: 0.7)
            }
            // The caret a line up, where it has the keys
            app.pressKey(.upArrow)
            Thread.sleep(forTimeInterval: 0.5)
            let log = (try? String(contentsOfFile: path, encoding: .utf8)) ?? "no file"
            if looks.last == "F" { kept[way + " " + screen, default: 0] += 1 }
            XCTContext.runActivity(named: "KEYPROBE \(number) \(way) \(screen) field \(looks.joined()): \(log)") { _ in }
        }
        for (number, way) in ["hold", "holdOnce", "bridge", "bridgeOnce"].enumerated() {
            let path = NSTemporaryDirectory() + "keyprobe-hold-\(number).txt"
            let app = launch(["-uiTestScreen", "gameCaretTab", "-keyProbe", path, "-caretWay", way]
                    + (way.hasPrefix("bridge") ? Self.lastingKeyboard : []))
            let field = app.textFields["Command"]
            guard field.waitForExistence(timeout: 30) else { continue }
            field.tap()
            Thread.sleep(forTimeInterval: 1)
            for key in ["l", "o"] { app.pressKey(key) }
            let state = {
                let has = NSPredicate(format: "hasKeyboardFocus == true").evaluate(with: field)
                return "\(has ? "F" : "-") \(field.value ?? "nothing")"
            }
            var looks = [state()]
            for seconds in [1.0, 0.05, 1.0, 0.05, 0.05, 1.1, 0.05, 0.05] {
                app.holdKey(.tab, for: seconds)
                Thread.sleep(forTimeInterval: 1.5)
                looks.append("\(seconds): " + state())
            }
            let log = (try? String(contentsOfFile: path, encoding: .utf8)) ?? "no file"
            XCTContext.runActivity(named: "KEYPROBE hold\(number) \(way) \(looks): \(log)") { _ in }
        }
        XCTFail("KEYPROBE total: the field kept the keys \(kept) of 3 each")
    }
}
