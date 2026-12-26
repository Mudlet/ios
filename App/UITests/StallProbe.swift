import ObjectiveC
import XCTest

/// A probe, never to be merged: which way has a Command key reach the app after a field was typed into, with the app
/// hung for 4 s as its on-screen keyboard goes, and without
final class StallProbe: UITestCase {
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

    @MainActor
    private func compare(_ part: Int) {
        continueAfterFailure = true
        let end = Date().addingTimeInterval(690)
        var turn = part
        while Date() < end {
            let way = Way.allCases[turn % 4]
            let stall = (turn / 4) % 2 == 0 ? 4 : 0
            turn += 1
            let app = launch(["-uiTestScreen", "game", "-keyProbe", "YES", "-keyStall", "\(stall)"])
            let line = app.textFields["Command"]
            guard line.waitForExistence(timeout: 30) else {
                Self.say("no line")
                continue
            }
            line.tap()
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
            line.typeText("welcome")
            press(way, in: app)
            // Whatever comes late too
            Thread.sleep(forTimeInterval: stall == 0 ? 2.5 : 7)
            Self.say("KEY \(way.rawValue)\(stall): done")
            for line in Self.log() { print("ATTACH     \(line)") }
            app.terminate()
        }
        XCTFail("a probe, failed to keep its log")
    }

    @MainActor func testA() { compare(0) }
    @MainActor func testB() { compare(1) }
    @MainActor func testC() { compare(4) }
    @MainActor func testD() { compare(6) }
}
