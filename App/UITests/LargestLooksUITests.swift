import XCTest

// Probe, never merged: the scripts' search that finds nothing, the callout and a script's window, upright and on its
// side, at the usual and the largest text, in pictures of the whole screen
final class LargestLooksUITests: UITestCase {
    @MainActor
    private func see(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    @MainActor
    private func eachWay(_ look: @MainActor (_ name: String, _ arguments: [String]) throws -> Void) rethrows {
        continueAfterFailure = true
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        for (way, orientation) in [("upright", UIDeviceOrientation.portrait), ("side", .landscapeLeft)] {
            for (size, arguments) in [("usual", []), ("largest", Self.largestText)] {
                XCUIDevice.shared.orientation = orientation
                Thread.sleep(forTimeInterval: 1)
                try look("\(way)-\(size)", arguments + ["-ignoreHardwareKeyboard", "YES"])
            }
        }
    }

    @MainActor
    func testTheScriptsSearch() throws {
        eachWay { name, arguments in
            let app = launch(["-uiTestScreen", "scripts"] + arguments)
            let search = app.searchFields.firstMatch
            for _ in 0..<3 where !search.waitForExistence(timeout: 5) {
                app.collectionViews.firstMatch.swipeDown()
            }
            guard search.exists else {
                see("search-\(name)-no-field")
                return XCTFail("\(name): no search field")
            }
            search.tap()
            app.typeText("hit")
            Thread.sleep(forTimeInterval: 2)
            see("search-\(name)-found")
            app.typeText("zzz")
            Thread.sleep(forTimeInterval: 2)
            see("search-\(name)-nothing")
            app.typeText("\n")
            Thread.sleep(forTimeInterval: 2)
            see("search-\(name)-nothing-keyboard-down")
            let nothing = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'No Results'")).firstMatch
            print("WALK search \(name): nothing \(nothing.exists ? "\(nothing.frame)" : "none")")
            for row in app.switches.allElementsBoundByIndex { print("WALK search \(name): \(row.label) \(row.frame)") }
        }
    }

    @MainActor
    func testTheCallout() throws {
        eachWay { name, arguments in
            let app = XCUIApplication()
            app.launchArguments += ["-noticesGallery", "callout", "-resetForUITests", "YES"] + arguments
            app.launch()
            let gotIt = app.buttons["Got it"]
            XCTAssertTrue(gotIt.waitForExistence(timeout: 30))
            Thread.sleep(forTimeInterval: 1)
            see("callout-\(name)")
            print("WALK callout \(name): \(gotIt.frame) of \(app.frame)")
            XCTAssertTrue(gotIt.isHittable, "\(name): Got it out of sight")
            app.scrollViews.firstMatch.swipeUp()
            see("callout-\(name)-scrolled")
            gotIt.tap()
            XCTAssertTrue(gotIt.waitForNonExistence(timeout: 10))
        }
    }

    @MainActor
    func testAScriptsWindow() throws {
        eachWay { name, arguments in
            _ = launch(["-uiTestScreen", "gameScriptWindows"] + arguments)
            Thread.sleep(forTimeInterval: 3)
            see("window-\(name)")
        }
    }

    /// Names a new alias in the alert, on its side at the largest text, and says whether the app is still there
    @MainActor
    private func name(_ way: String, _ round: Int) {
        XCUIDevice.shared.orientation = .portrait
        let app = launch(["-uiTestScreen", "scripts", "-ignoreHardwareKeyboard", "YES"] + Self.largestText)
        let aliases = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Aliases'")).firstMatch
        guard aliases.waitForExistence(timeout: 30) else { return print("WALK naming \(way) \(round): no aliases") }
        tapOnceStill(aliases)
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 2)
        tapOnceStill(app.navigationBars.buttons["Add"].firstMatch)
        tapOnceStill(app.buttons.matching(NSPredicate(format: "label == 'New Item'")).firstMatch)
        let field = app.alerts.textFields.firstMatch
        guard field.waitForExistence(timeout: 10) else { return print("WALK naming \(way) \(round): no alert") }
        app.typeText("Look about")
        let button = app.alerts.buttons["Add"]
        switch way {
        case "middle": button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        case "top": button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        case "return": app.typeText("\n")
        default: try? app.performAccessibilityAudit(for: [.textClipped]) { _ in true }
        }
        Thread.sleep(forTimeInterval: 6)
        let alive = app.state == .runningForeground
        print(
            "WALK naming \(way) \(round): alive \(alive), alert up \(alive && field.exists), named \(alive && app.navigationBars["Look about"].exists)"
        )
        if round == 1 { see("naming-\(way)") }
        app.terminate()
    }

    @MainActor
    func testNamingByAdd() throws {
        continueAfterFailure = true
        for round in 1...10 { name("top", round) }
        for round in 1...2 { name("middle", round) }
    }

    @MainActor
    func testNamingByReturn() throws {
        continueAfterFailure = true
        for round in 1...10 { name("return", round) }
    }

    @MainActor
    func testNamingAudited() throws {
        continueAfterFailure = true
        for round in 1...5 { name("audit", round) }
    }

    // The longest alerts without a field, over the keyboard
    @MainActor
    func testLongAlertsOverTheKeyboard() throws {
        continueAfterFailure = true
        for alert in ["alertSecure", "alertFile"] {
            for audited in [false, true] {
                XCUIDevice.shared.orientation = .portrait
                let app = launch(["-uiTestScreen", alert, "-ignoreHardwareKeyboard", "YES"] + Self.largestText)
                XCUIDevice.shared.orientation = .landscapeLeft
                let line = app.textFields["Command"]
                guard line.waitForExistence(timeout: 20) else { print("WALK \(alert): no line"); continue }
                line.tap()
                let keys = app.keyboards.firstMatch.waitForExistence(timeout: 5)
                let shown = app.alerts.firstMatch.waitForExistence(timeout: 40)
                Thread.sleep(forTimeInterval: 2)
                see("\(alert)-\(audited ? "audited" : "plain")")
                if audited { try? app.performAccessibilityAudit(for: [.textClipped]) { _ in true } }
                app.alerts.firstMatch.scrollViews.firstMatch.exists
                    ? app.alerts.firstMatch.scrollViews.firstMatch.swipeUp() : ()
                Thread.sleep(forTimeInterval: 4)
                print(
                    "WALK \(alert) audited \(audited): keyboard \(keys), shown \(shown), alive \(app.state == .runningForeground)"
                )
                see("\(alert)-\(audited ? "audited" : "plain")-after")
                app.terminate()
            }
        }
    }
}
