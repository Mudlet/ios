import XCTest

// Probe, not for main: what each hardware key reaches on each kind of screen, under each candidate fix
final class KeyProbeUITests: UITestCase {
    private static let path = "/tmp/mudlet-key-probe.log"
    private var read = 0

    @MainActor
    private func start(_ fix: String, _ arguments: [String]) -> XCUIApplication {
        read = 0
        try? FileManager.default.removeItem(atPath: Self.path)
        let app = XCUIApplication()
        app.launchArguments +=
            arguments + ["-keyProbe", "YES", "-keyFix", fix.isEmpty ? "none" : fix]
            + Self.noNotificationsExplanation + Self.reset
        app.launch()
        return app
    }

    private func dump(_ step: String) {
        let lines = ((try? String(contentsOfFile: Self.path, encoding: .utf8)) ?? "no log")
            .split(separator: "\n").map(String.init)
        for line in lines.dropFirst(read) { print("PROBE     \(line)") }
        read = lines.count
        print("PROBE   ^ \(step)")
    }

    /// Presses the key and says whether what it should show came, or what it should close went
    @MainActor @discardableResult
    private func press(
        _ app: XCUIApplication, _ key: String, _ flags: XCUIElement.KeyModifierFlags = [], _ name: String,
        shows: XCUIElement? = nil, hides: XCUIElement? = nil
    ) -> Bool {
        dump("before \(name)")
        app.typeKey(key, modifierFlags: flags)
        let done =
            shows.map { $0.waitForExistence(timeout: 3) } ?? hides.map { $0.waitForNonExistence(timeout: 3) } ?? false
        dump("after \(name)")
        print("PROBE RESULT \(name): \(done ? "WORKED" : "NOTHING")")
        return done
    }

    @MainActor
    private func list(_ fix: String) {
        print("PROBE ===== list, fix '\(fix)'")
        let app = start(fix, Self.fakeEngine + Self.noGameTour + Self.noCallouts)
        let open = app.buttons["Help and about"]
        guard open.waitForExistence(timeout: 30) else { return print("PROBE no list") }
        let about = app.navigationBars["Help and about"]
        if !press(app, "?", .command, "list Command-?", shows: about) {
            open.tap()
            _ = about.waitForExistence(timeout: 5)
        }
        press(app, XCUIKeyboardKey.escape.rawValue, [], "about Escape", hides: about)
        app.terminate()
    }

    @MainActor
    private func game(_ fix: String) {
        print("PROBE ===== game, fix '\(fix)'")
        let app = start(fix, ["-uiTestScreen", "game"] + Self.noGameTour + Self.noCallouts)
        let scripts = app.buttons["Scripts of Fake"]
        guard scripts.waitForExistence(timeout: 30) else { return print("PROBE no game") }
        let triggers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Triggers")).firstMatch
        if !press(app, "e", .command, "game Command-E", shows: triggers) {
            scripts.tap()
            _ = triggers.waitForExistence(timeout: 5)
        }
        if !press(app, XCUIKeyboardKey.escape.rawValue, [], "library Escape", hides: triggers) {
            app.buttons["Done"].firstMatch.tap()
            _ = triggers.waitForNonExistence(timeout: 5)
        }
        let field = app.textFields["Command"]
        if field.exists {
            field.tap()
            if press(app, "e", .command, "field Command-E", shows: triggers) {
                app.buttons["Done"].firstMatch.tap()
                _ = triggers.waitForNonExistence(timeout: 5)
            }
        }
        let search = app.textFields["Search the game's text"]
        if !press(app, "f", .command, "game Command-F", shows: search) {
            app.buttons["Game"].tap()
            app.buttons["Search the text"].tap()
            _ = search.waitForExistence(timeout: 5)
        }
        search.typeText("zzz")
        press(app, "g", .command, "search Command-G", shows: app.staticTexts["No more above"])
        press(app, XCUIKeyboardKey.escape.rawValue, [], "search Escape", hides: search)
        app.terminate()
    }

    @MainActor
    private func notices(_ fix: String) {
        print("PROBE ===== tour and callout, fix '\(fix)'")
        let tour = start(fix, ["-noticesGallery", "tour"])
        let next = tour.buttons["Next"]
        let back = tour.buttons["Back"]
        if next.waitForExistence(timeout: 30) {
            press(tour, XCUIKeyboardKey.return.rawValue, [], "tour Return", shows: back)
        }
        tour.terminate()
        let callout = start(fix, ["-noticesGallery", "callout"])
        let title = callout.staticTexts["Switch between your games"]
        if title.waitForExistence(timeout: 30) {
            press(callout, XCUIKeyboardKey.return.rawValue, [], "callout Return", hides: title)
        }
        callout.terminate()
    }

    @MainActor
    private func port(_ fix: String) {
        print("PROBE ===== port, fix '\(fix)'")
        let app = start(fix, Self.fakeEngine + Self.noGameTour + Self.noCallouts)
        guard app.buttons["Add a game"].waitForExistence(timeout: 30) else { return print("PROBE no list") }
        app.buttons["Add a game"].tap()
        let name = app.textFields["Name"]
        _ = name.waitForExistence(timeout: 10)
        name.tap()
        name.typeText("Test Game")
        app.textFields["Address"].tap()
        app.textFields["Address"].typeText("fake.example")
        let port = app.textFields["Port"]
        port.doubleTap()
        port.typeText("4000")
        dump("port reads \(port.value ?? "nothing")")
        press(app, XCUIKeyboardKey.return.rawValue, [], "port Return", hides: name)
        app.terminate()
    }

    @MainActor func testNoFix() throws { list(""); game(""); notices(""); port("") }
    @MainActor func testMenuEnabledFindRemoved() throws { list("mf"); game("mf") }
    @MainActor func testMenuRebuiltFindRemoved() throws { list("bf"); game("bf") }
    @MainActor func testAll() throws { list("mft"); game("mft"); notices("mft") }
}
