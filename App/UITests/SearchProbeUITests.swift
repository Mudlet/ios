import XCTest

/// Whether the first tap or Esc on what opens over a screen's active search closes it, and what is left of the search
final class SearchProbeUITests: UITestCase {
    @MainActor
    private func probe(_ screen: String, _ what: String, open: (XCUIApplication) -> XCUIElement, close: (XCUIApplication) -> XCUIElement) {
        for text in ["", "a"] {
            for esc in [false, true] {
                if esc, UIDevice.current.userInterfaceIdiom != .pad { continue }
                for i in 1...3 {
                    let name = "\(what) \(text.isEmpty ? "empty" : "typed") \(esc ? "Esc" : "tap") \(i)"
                    let app = launch(["-uiTestScreen", screen] + Self.lastingKeyboard)
                    let search = app.searchFields.firstMatch
                    guard search.waitForExistence(timeout: 20) else { print("FOUND \(name): no search"); continue }
                    search.tap()
                    if !text.isEmpty { app.pressKey(text) }
                    let shown = open(app)
                    guard shown.waitForExistence(timeout: 10) else {
                        screenshot(app, named: "none \(name)")
                        print("FOUND \(name): nothing opened")
                        continue
                    }
                    screenshot(app, named: "open \(name)")
                    if esc {
                        app.pressKey(.escape)
                    } else {
                        let button = close(app)
                        guard button.waitForExistence(timeout: 5) else { print("FOUND \(name): no Cancel"); continue }
                        button.tap()
                    }
                    let gone = shown.waitForNonExistence(timeout: 4)
                    screenshot(app, named: "after \(name)")
                    print("FOUND \(name): closed by one \(gone), the search \(app.searchFields.firstMatch.exists ? "\(app.searchFields.firstMatch.value ?? "")" : "gone")")
                }
            }
        }
    }

    @MainActor
    func testScriptsName() throws {
        probe("scripts", "scripts name") {
            $0.pressKey("n", modifierFlags: .command)
            return $0.alerts.firstMatch
        } close: {
            $0.alerts.buttons["Cancel"].firstMatch
        }
    }

    @MainActor
    func testPackagesAddress() throws {
        probe("packages", "packages address") {
            let menu = $0.navigationBars.buttons["Install"].firstMatch
            guard menu.waitForExistence(timeout: 5) else { return $0.alerts.firstMatch }
            menu.tap()
            let item = $0.buttons["Install from a Web Address"].firstMatch
            if item.waitForExistence(timeout: 5) { item.tap() }
            return $0.alerts.firstMatch
        } close: {
            $0.alerts.buttons["Cancel"].firstMatch
        }
    }

    @MainActor
    func testPackagesFile() throws {
        probe("packages", "packages file") {
            $0.pressKey("o", modifierFlags: .command)
            return $0.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        } close: {
            $0.navigationBars["FullDocumentManagerViewControllerNavigationBar"].buttons["Cancel"].firstMatch
        }
    }
}
