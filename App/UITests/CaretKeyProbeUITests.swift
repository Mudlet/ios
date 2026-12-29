import XCTest

/// A probe, never to merge: how often the first Tab after a launch is lost, and where
final class CaretKeyProbeUITests: UITestCase {
    @MainActor
    func testTheFirstTab() throws {
        continueAfterFailure = true
        var lost: [String: Int] = [:]
        var tried: [String: Int] = [:]
        for number in 0..<110 {
            let way = ["at once", "after 1.5 s"][number % 2]
            let path = NSTemporaryDirectory() + "keyprobe-\(number).txt"
            let app = launch(["-uiTestScreen", "gameCaretTabLong", "-keyProbe", path] + Self.lastingKeyboard)
            let field = app.textFields["Command"]
            guard field.waitForExistence(timeout: 30) else {
                XCTContext.runActivity(named: "KEYPROBE \(number) no field") { _ in }
                continue
            }
            field.tap()
            if way != "at once" { Thread.sleep(forTimeInterval: 1.5) }
            let pressed = Date()
            app.pressKey(.tab)
            let took = Date().timeIntervalSince(pressed)
            Thread.sleep(forTimeInterval: 2)
            let first = (try? String(contentsOfFile: path, encoding: .utf8)) ?? "no file"
            let carets = first.components(separatedBy: "caret key").count - 1
            tried[way, default: 0] += 1
            if carets != 1 { lost[way, default: 0] += 1 }
            XCTContext.runActivity(named: "KEYPROBE \(number) \(way): \(carets) carets, sent in \(took): \(first)") {
                _ in
            }
            if carets == 0 {
                app.pressKey(.tab)
                Thread.sleep(forTimeInterval: 2)
                let second = (try? String(contentsOfFile: path, encoding: .utf8)) ?? "no file"
                let still = NSPredicate(format: "hasKeyboardFocus == true").evaluate(with: field)
                let more = second.dropFirst(first.count)
                XCTContext.runActivity(named: "KEYPROBE \(number) again, field focused \(still): \(more)") { _ in }
            }
        }
        XCTFail("KEYPROBE total: tried \(tried), not once \(lost)")
    }
}
