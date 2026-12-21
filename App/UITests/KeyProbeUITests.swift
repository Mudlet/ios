import XCTest

// Probe, not for main: whether a key the app does not act on ever reached it, on each kind of screen
final class KeyProbeUITests: UITestCase {
    private static let path = "/tmp/mudlet-key-probe.log"
    private static let quiet = ["-notificationsDeclined", "YES", "-gameTourShown", "YES", "-calloutsDismissed", "YES"]
    private var read = 0

    @MainActor
    private func start(_ fix: String, _ arguments: [String]) -> XCUIApplication {
        print("PROBE ===== \(arguments.prefix(2).joined(separator: " ")) fix '\(fix)'")
        read = 0
        try? FileManager.default.removeItem(atPath: Self.path)
        let app = XCUIApplication()
        app.launchArguments += arguments + ["-keyProbe", "YES", "-keyFix", fix.isEmpty ? "none" : fix] + Self.reset
        app.launch()
        return app
    }

    private func flush(_ step: String) {
        let lines = ((try? String(contentsOfFile: Self.path, encoding: .utf8)) ?? "no log")
            .split(separator: "\n").map(String.init)
        for line in lines.dropFirst(read) { print("PROBE     \(line)") }
        read = lines.count
        print("PROBE   ^ \(step)")
    }

    /// Presses the key, again if nothing came of it, then with its modifier held a while: which of them did it
    @MainActor
    private func press(
        _ app: XCUIApplication, _ key: String, _ flags: XCUIElement.KeyModifierFlags, _ name: String,
        done: () -> Bool
    ) {
        flush("before \(name)")
        for attempt in ["once", "twice", "slowly"] {
            if attempt == "slowly" {
                XCUIElement.perform(withKeyModifiers: flags) {
                    Thread.sleep(forTimeInterval: 1)
                    app.typeKey(key, modifierFlags: [])
                }
            } else {
                app.typeKey(key, modifierFlags: flags)
            }
            Thread.sleep(forTimeInterval: 2)
            let worked = done()
            flush("\(name), \(attempt)")
            print("PROBE RESULT \(name), \(attempt): \(worked ? "WORKED" : "NOTHING")")
            if worked { return }
        }
    }

    @MainActor
    private func list(_ fix: String) {
        let app = start(fix, Self.fakeEngine + Self.quiet)
        let open = app.buttons["Help and about"]
        guard open.waitForExistence(timeout: 30) else { return print("PROBE no list") }
        let about = app.navigationBars["Help and about"]
        press(app, "?", .command, "list Command-?") { about.exists }
        if !about.exists { open.tap() }
        _ = about.waitForExistence(timeout: 5)
        press(app, XCUIKeyboardKey.escape.rawValue, [], "about Escape") { !about.exists }
        app.terminate()
    }

    @MainActor
    private func game(_ fix: String) {
        let app = start(fix, ["-uiTestScreen", "game"] + Self.quiet)
        let scripts = app.buttons["Scripts of Fake"]
        guard scripts.waitForExistence(timeout: 30) else { return print("PROBE no game") }
        let triggers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Triggers")).firstMatch
        press(app, "e", .command, "game Command-E") { triggers.exists }
        if !triggers.exists { scripts.tap() }
        _ = triggers.waitForExistence(timeout: 5)
        press(app, XCUIKeyboardKey.escape.rawValue, [], "library Escape") { !triggers.exists }
        app.terminate()
    }

    /// The control: Control-Tab and Command-1 work in GameSwitcherUITests, as the first keys pressed, nothing focused
    @MainActor
    private func switcher(_ fix: String) {
        let app = start(fix, Self.fakeEngine + Self.quiet)
        for name in ["Abandoned Realms", "Achaea"] {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            guard row.waitForExistence(timeout: 30) else { return print("PROBE no row") }
            row.tap()
            _ = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(name), Connected"))
                .firstMatch.waitForExistence(timeout: 10)
            if name == "Abandoned Realms" { backToList(app) }
        }
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms, Connected'"))
            .firstMatch
        let second = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Achaea, Connected'")).firstMatch
        press(app, "1", .command, "switcher Command-1") { first.exists }
        press(app, XCUIKeyboardKey.tab.rawValue, .control, "switcher Control-Tab") { second.exists }
        let close = app.buttons["Close"].firstMatch
        press(app, "p", .command, "switcher Command-P") { close.exists }
        app.terminate()
    }

    @MainActor
    private func tour(_ fix: String) {
        let app = start(fix, ["-noticesGallery", "tour"])
        guard app.buttons["Next"].waitForExistence(timeout: 30) else { return print("PROBE no tour") }
        press(app, XCUIKeyboardKey.return.rawValue, [], "tour Return") { app.buttons["Back"].exists }
        app.terminate()
    }

    // Named for their order: no fix first and last, as the last probe's one run without a fix was its last
    @MainActor func test1NoFix() throws { list(""); game(""); switcher(""); tour("") }
    @MainActor func test2Taker() throws { list("t"); game("t"); tour("t") }
    @MainActor func test3Find() throws { game("f") }
    @MainActor func test4NoFixAgain() throws { game(""); switcher("") }
}
