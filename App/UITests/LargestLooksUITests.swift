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
}

