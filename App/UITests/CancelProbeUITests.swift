import XCTest

final class CancelProbeUITests: UITestCase {
    private let trace = URL(fileURLWithPath: "/tmp/cancel-trace.log")

    @MainActor
    private func firsts(_ fix: String, escape: Bool = false, typed: Bool = false, times: Int = 6) {
        var missed = 0
        for i in 1...times {
            let app = launch(Self.lastingKeyboard + ["-cancelFix", fix])
            let field = app.textFields["Name"]
            try? Data().write(to: trace)
            app.searchFields.firstMatch.tap()
            if typed { app.pressKey("a") }
            app.pressKey("n", modifierFlags: .command)
            let opened = field.waitForExistence(timeout: 8)
            var sent = [Date().timeIntervalSince1970]
            func close() { if escape { app.pressKey(.escape) } else { app.buttons["Cancel"].firstMatch.tap() } }
            close()
            while !field.waitForNonExistence(timeout: 4), sent.count < 4 {
                sent.append(Date().timeIntervalSince1970)
                close()
            }
            if sent.count > 1 { missed += 1 }
            let query = app.searchFields.firstMatch.value as? String ?? "-"
            let name = "\(fix)\(escape ? " Esc" : "")\(typed ? " typed" : "")"
            print("FOUND \(name) \(i): opened \(opened), closed after \(sent.count), then the search holds \(query)")
            for line in ((try? String(contentsOf: trace, encoding: .utf8)) ?? "").split(separator: "\n") {
                let parts = line.split(separator: " ", maxSplits: 1)
                guard parts.count == 2, let at = Double(parts[0]) else { continue }
                print("TRACE \(name) \(i): " + String(format: "%.2f ", at - sent[0]) + parts[1])
            }
            if i == times { print("FOUND \(name) in all: \(missed) of \(times) missed") }
        }
    }

    @MainActor
    func testNoneCancel() throws { firsts("none") }
    @MainActor
    func testNoneEscape() throws { firsts("none", escape: true, typed: true) }
    @MainActor
    func testFocusCancel() throws { firsts("focus") }
    @MainActor
    func testFocusEscape() throws { firsts("focus", escape: true, typed: true) }
    @MainActor
    func testPresentCancel() throws { firsts("present") }
    @MainActor
    func testPresentEscape() throws { firsts("present", escape: true, typed: true) }
    @MainActor
    func testControllerCancel() throws { firsts("controller") }
    @MainActor
    func testControllerEscape() throws { firsts("controller", escape: true, typed: true) }
    @MainActor
    func testBothCancel() throws { firsts("both") }
    @MainActor
    func testBothEscape() throws { firsts("both", escape: true, typed: true) }
    @MainActor
    func testLateCancel() throws { firsts("late") }
    @MainActor
    func testLateEscape() throws { firsts("late", escape: true, typed: true) }
}
