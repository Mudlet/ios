import ObjectiveC
import XCTest

// Probe, not for main: ways to deliver a key to the app, and what takes Command-? and offers a strong password
final class KeyProbeUITests: UITestCase {
    private static let path = "/tmp/mudlet-key-probe.log"
    private static let quiet = ["-notificationsDeclined", "YES", "-gameTourShown", "YES", "-calloutsDismissed", "YES"]
    private var read = 0

    /// Ways to press Escape or Return, which typeKey alone never delivers
    private enum Way: String, CaseIterable { case typeKey, capsLock, hid, period }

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
        for line in lines.dropFirst(read) where !line.contains("watching") && !line.contains("unwatched") {
            print("PROBE     \(line)")
        }
        read = lines.count
        print("PROBE   ^ \(step)")
    }

    /// Shift down and up, which types nothing: the simulator attaches its keyboard on the first key, and loses that one
    @MainActor
    private func wake() {
        XCUIElement.perform(withKeyModifiers: .shift) {}
        Thread.sleep(forTimeInterval: 1)
    }

    /// A key by its HID usage, as a keyboard sends it: XCUIDevice's own way for the device's buttons
    @MainActor
    private func hid(_ usage: UInt32) {
        guard let events: AnyClass = NSClassFromString("XCDeviceEvent"),
            let make = class_getClassMethod(events, NSSelectorFromString("deviceEventWithPage:usage:duration:")),
            let send = class_getInstanceMethod(XCUIDevice.self, NSSelectorFromString("performDeviceEvent:error:"))
        else { return print("PROBE no device events") }
        typealias Make = @convention(c) (AnyClass, Selector, UInt32, UInt32, Double) -> Unmanaged<AnyObject>?
        typealias Send = @convention(c) (AnyObject, Selector, AnyObject, UnsafeMutableRawPointer?) -> Bool
        let event = unsafeBitCast(method_getImplementation(make), to: Make.self)(
            events, method_getName(make), 7, usage, 0.05)
        guard let event = event?.takeUnretainedValue() else { return print("PROBE no device event made") }
        let sent = unsafeBitCast(method_getImplementation(send), to: Send.self)(
            XCUIDevice.shared, method_getName(send), event, nil)
        print("PROBE hid \(usage) sent \(sent)")
    }

    @MainActor
    private func press(_ app: XCUIApplication, _ key: XCUIKeyboardKey, _ way: Way) {
        switch way {
        case .typeKey: app.typeKey(key, modifierFlags: [])
        case .capsLock: app.typeKey(key, modifierFlags: .capsLock)
        case .hid: hid(key == .escape ? 0x29 : 0x28)
        // iOS's other key for a cancel
        case .period: app.typeKey(".", modifierFlags: .command)
        }
        Thread.sleep(forTimeInterval: 2)
    }

    private func result(_ name: String, _ worked: Bool) {
        flush(name)
        print("PROBE RESULT \(name): \(worked ? "WORKED" : "NOTHING")")
    }

    @MainActor func test1WokenCommandE() throws {
        for _ in 0..<2 {
            let app = start("", ["-uiTestScreen", "game"] + Self.quiet)
            guard app.buttons["Scripts of Fake"].waitForExistence(timeout: 30) else { return print("PROBE no game") }
            wake()
            app.typeKey("e", modifierFlags: .command)
            let triggers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Triggers")).firstMatch
            result("woken Command-E, first press", triggers.waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor func test2Escape() throws {
        let app = start("", Self.fakeEngine + Self.quiet)
        let open = app.buttons["Help and about"]
        guard open.waitForExistence(timeout: 30) else { return print("PROBE no list") }
        let about = app.navigationBars["Help and about"]
        wake()
        for way in Way.allCases {
            if !about.exists { open.tap() }
            guard about.waitForExistence(timeout: 5) else { return print("PROBE no about") }
            press(app, .escape, way)
            result("Escape by \(way.rawValue)", !about.exists)
        }
        app.terminate()
    }

    @MainActor func test3Return() throws {
        for way in Way.allCases where way != .period {
            let app = start("", ["-noticesGallery", "tour"])
            guard app.buttons["Next"].waitForExistence(timeout: 30) else { return print("PROBE no tour") }
            wake()
            press(app, .return, way)
            result("tour Return by \(way.rawValue)", app.buttons["Back"].exists)
            app.terminate()
        }
    }

    @MainActor func test4Help() throws {
        for fix in ["", "q", "h", "x"] {
            let app = start(fix, Self.fakeEngine + Self.quiet)
            guard app.buttons["Help and about"].waitForExistence(timeout: 30) else { return print("PROBE no list") }
            let about = app.navigationBars["Help and about"]
            wake()
            let ways: [(String, XCUIElement.KeyModifierFlags)] = [("?", .command), ("/", [.command, .shift])]
            for (key, flags) in ways {
                app.typeKey(key, modifierFlags: flags)
                Thread.sleep(forTimeInterval: 2)
                result("fix '\(fix)' Command \(key)", about.exists)
                if about.exists { app.buttons["Done"].firstMatch.tap() }
                _ = about.waitForNonExistence(timeout: 3)
            }
            app.terminate()
        }
    }

    @MainActor func test5Password() throws {
        for fix in ["", "u", "o", "p", "v"] {
            let app = start(fix, Self.fakeEngine + Self.quiet)
            guard app.buttons["Add a game"].waitForExistence(timeout: 30) else { return print("PROBE no list") }
            app.buttons["Add a game"].tap()
            let password = app.secureTextFields["Password"]
            guard password.waitForExistence(timeout: 10) else { return print("PROBE no editor") }
            password.tap()
            password.typeText("secret")
            Thread.sleep(forTimeInterval: 1)
            let letters = (password.value as? String)?.count ?? 0
            screenshot(app, named: "password-\(fix.isEmpty ? "none" : fix)")
            print("PROBE RESULT password fix '\(fix)': \(letters) letters \(letters == 6 ? "WORKED" : "NOTHING")")
            app.terminate()
        }
    }
}
