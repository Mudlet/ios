import ObjectiveC
import XCTest

/// A probe, never to be merged: which way has a Command key reach the app after a field was typed into, with the app
/// hung for 4 s as its on-screen keyboard goes, and without
final class TipProbe: UITestCase {
    private enum Way: String, CaseIterable {
        /// As main: F19, 0.5 s
        case f19
        /// Attached by the runner, F19, 0.5 s
        case attachF19
        /// Attached by the runner, 0.5 s
        case attach
        /// Attached by the runner, until the app shows no keyboard
        case attachSettle
    }

    private static let path = "/tmp/mudlet-key-probe.log"

    private static func say(_ text: String) {
        print(String(format: "ATTACH %.3f %@", Date().timeIntervalSince1970, text))
    }

    private static func log() -> [String] {
        ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    private static func attach() {
        typealias Attach = @convention(c) (Bool, UInt32) -> Void
        guard
            let kit = dlopen("/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices", RTLD_NOW),
            let found = dlsym(kit, "GSEventSetHardwareKeyboardAttached")
        else { return say("cannot attach") }
        unsafeBitCast(found, to: Attach.self)(true, 0)
    }

    @MainActor
    private func press(_ way: Way, in app: XCUIApplication) {
        if way != .f19 { Self.attach() }
        switch way {
        case .f19, .attachF19:
            app.typeKey(.F19, modifierFlags: .control)
            Thread.sleep(forTimeInterval: 0.5)
        case .attach: Thread.sleep(forTimeInterval: 0.5)
        case .attachSettle:
            let end = Date().addingTimeInterval(10)
            var looks = 0
            while Date() < end {
                looks += 1
                if !app.keyboards.firstMatch.exists { break }
            }
            Self.say("settled after \(looks) looks, \(10 - end.timeIntervalSinceNow) s")
        }
        Self.say("presses")
        app.typeKey("g", modifierFlags: .command)
    }

    /// Whether iOS has shown its keyboard's tip on sliding a finger over the letters
    private static func setTip(shown: Bool) {
        let domain = "com.apple.keyboard.preferences" as CFString
        let key = "DidShowContinuousPathIntroduction" as CFString
        CFPreferencesSetAppValue(key, shown ? kCFBooleanTrue : kCFBooleanFalse, domain)
        let kept = CFPreferencesAppSynchronize(domain)
        say("tip shown before: \(String(describing: CFPreferencesCopyAppValue(key, domain))), kept \(kept)")
    }

    @MainActor
    private func compare(_ part: Int) {
        continueAfterFailure = true
        let end = Date().addingTimeInterval(560)
        let ways: [Way] = [.attachF19, .attach]
        var turn = part
        while Date() < end {
            let way = ways[turn % 2]
            let tip = (turn / 2) % 2 == 0
            turn += 1
            Self.setTip(shown: !tip)
            let app = launch(["-uiTestScreen", "game", "-keyProbe", "YES"])
            // As GameExtrasUITests.testTheSearchStepsWithCommandGAndClosesWithEscape, which lost one
            app.buttons["Game"].tap()
            app.buttons["Search the text"].tap()
            let line = app.textFields["Search the game's text"]
            guard line.waitForExistence(timeout: 30) else {
                Self.say("no line")
                continue
            }
            line.typeText("welcome")
            press(way, in: app)
            // Whatever comes late too
            Thread.sleep(forTimeInterval: 2.5)
            let seen = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS 'Speed up your typing' OR label == 'Continue'"))
                .firstMatch.exists
            Self.say("found \(app.staticTexts["Found"].exists)")
            if seen || !tip { Thread.sleep(forTimeInterval: seen ? 6 : 0) }
            Self.say("KEY \(way.rawValue)\(tip ? "Tip" : "")\(seen ? "Seen" : ""): done")
            for line in Self.log() { print("ATTACH     \(line)") }
            if turn < part + 5 { screenshot(app, named: "tip-\(turn)") }
            app.terminate()
        }
        XCTFail("a probe, failed to keep its log")
    }

    @MainActor func testA() { compare(0) }
    @MainActor func testB() { compare(1) }
    @MainActor func testC() { compare(2) }
}
