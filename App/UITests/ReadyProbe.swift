import ObjectiveC
import XCTest

/// A probe, never to be merged: which way has the keyboard ready for the first Command key after a launch. Quick
/// launches, one key each; without the pause after F19 to make a loss likelier, as well as with it
final class ReadyProbe: UITestCase {
    private enum Way: String, CaseIterable {
        /// As main: F19, 0.5 s
        case f19
        /// F19, no pause
        case f19AtOnce
        /// Attached by the runner, 0.5 s, F19, no pause
        case askedF19AtOnce
        /// Attached by the runner, 0.5 s
        case asked
        /// Attached by the runner, no pause
        case askedAtOnce
        /// `lastingKeyboard`, nothing before the key
        case kept
    }

    private static let path = "/tmp/mudlet-key-probe.log"

    private static func say(_ text: String) {
        print(String(format: "ATTACH %.3f %@", Date().timeIntervalSince1970, text))
    }

    private static func log() -> [String] {
        ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    private static func attach(_ on: Bool) {
        typealias Attach = @convention(c) (Bool, UInt32) -> Void
        guard
            let kit = dlopen("/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices", RTLD_NOW),
            let found = dlsym(kit, "GSEventSetHardwareKeyboardAttached")
        else { return say("cannot attach") }
        unsafeBitCast(found, to: Attach.self)(on, 0)
    }

    /// What became of a Command-G: its events in what UIKit was given since `before`
    private static func result(_ before: Int) -> String {
        let end = Date().addingTimeInterval(3)
        var seen = "LOST"
        repeat {
            for line in log().dropFirst(before) {
                let part = line.split(separator: " ").map(String.init)
                guard part.count > 5, part[1] == "event", part[2] == "10", part[3] == "down" else { continue }
                if (Int(part[5]) ?? 0) & 0x100000 != 0 { return "came" }
                seen = "NO COMMAND"
            }
            Thread.sleep(forTimeInterval: 0.05)
        } while Date() < end
        return seen
    }

    @MainActor
    private func press(_ way: Way, in app: XCUIApplication) {
        if [.askedF19AtOnce, .asked, .askedAtOnce].contains(way) {
            Self.attach(true)
            if way != .askedAtOnce { Thread.sleep(forTimeInterval: 0.5) }
        }
        if [.f19, .f19AtOnce, .askedF19AtOnce].contains(way) {
            app.typeKey(.F19, modifierFlags: .control)
            if way == .f19 { Thread.sleep(forTimeInterval: 0.5) }
        }
        app.typeKey("g", modifierFlags: .command)
    }

    @MainActor
    private func compare(_ part: Int, slowed: Bool) {
        continueAfterFailure = true
        let stop = Stop()
        if slowed {
            for _ in 0..<2 {
                Thread.detachNewThread {
                    var x = 1.0
                    while !stop.now { for _ in 0..<100_000 { x = (x * 1.0000001).truncatingRemainder(dividingBy: 7) } }
                    if x < 0 { print(x) }
                }
            }
        }
        defer { stop.now = true }
        let end = Date().addingTimeInterval(690)
        var tally: [String: Int] = [:]
        var turn = part
        while Date() < end {
            let way = Way.allCases[(turn + turn / Way.allCases.count) % Way.allCases.count]
            turn += 1
            let app = launch(
                ["-uiTestScreen", "game", "-keyProbe", "YES"] + (way == .kept ? Self.lastingKeyboard : []))
            let line = app.textFields["Command"]
            guard line.waitForExistence(timeout: 30) else {
                Self.say("no line")
                continue
            }
            line.tap()
            let before = Self.log().count
            press(way, in: app)
            let became = Self.result(before)
            tally["\(way.rawValue) \(became)", default: 0] += 1
            Self.say("KEY \(way.rawValue): \(became)")
            if became != "came" || turn < part + 7 { for line in Self.log() { print("ATTACH     \(line)") } }
            app.terminate()
        }
        for (name, count) in tally.sorted(by: { $0.key < $1.key }) {
            Self.say("COUNT \(slowed ? "slowed" : "plain") \(name) \(count)")
        }
        XCTFail("a probe, failed to keep its log")
    }

    @MainActor func testA() { compare(0, slowed: false) }
    @MainActor func testB() { compare(1, slowed: true) }
    @MainActor func testC() { compare(2, slowed: false) }
    @MainActor func testD() { compare(3, slowed: true) }
    @MainActor func testE() { compare(4, slowed: false) }
    @MainActor func testF() { compare(5, slowed: true) }
}

private final class Stop: @unchecked Sendable { var now = false }
