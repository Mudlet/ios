import ObjectiveC
import XCTest

/// A probe, never to be merged: whether typeKey loses a Command key where it has to attach the keyboard itself, and
/// not where the keyboard is attached as it is called. Each way in turn, in one launch after another, each press from
/// the same start: the keyboard detached 2 s before, a text field focused
final class AttachProbe: UITestCase {
    private enum Way: String, CaseIterable {
        /// typeKey alone
        case cold
        /// As main: F19, 0.5 s
        case f19
        /// F19, 2.5 s, by when the on-screen keyboard is back
        case f19Late
        /// F19, then detached 0.3 s before typeKey
        case f19Detached
        /// Attached by the runner 0.5 s before
        case asked
        /// Attached by the runner 3 s before
        case askedLate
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
        switch way {
        case .cold: break
        case .f19, .f19Late, .f19Detached:
            app.typeKey(.F19, modifierFlags: .control)
            Thread.sleep(forTimeInterval: way == .f19Late ? 2.5 : 0.5)
            if way == .f19Detached {
                Self.attach(false)
                Thread.sleep(forTimeInterval: 0.3)
            }
        case .asked, .askedLate:
            Self.attach(true)
            Thread.sleep(forTimeInterval: way == .asked ? 0.5 : 3)
        }
        app.typeKey("g", modifierFlags: .command)
    }

    @MainActor
    private func compare(_ part: Int, slowed: Bool) {
        continueAfterFailure = true
        let stop = Stop()
        if slowed {
            Thread.detachNewThread {
                var x = 1.0
                while !stop.now { for _ in 0..<100_000 { x = (x * 1.0000001).truncatingRemainder(dividingBy: 7) } }
                if x < 0 { print(x) }
            }
        }
        defer { stop.now = true }
        let end = Date().addingTimeInterval(660)
        var tally: [String: Int] = [:]
        var turn = part
        var launches = 0
        while Date() < end {
            let app = launch(["-keyProbe", "YES"])
            launches += 1
            app.tapUncovered(listedGame(app, "Abandoned Realms"))
            _ = app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 30)
            app.buttons["Game"].tap()
            app.buttons["Search the text"].tap()
            let field = app.textFields["Search the game's text"]
            guard field.waitForExistence(timeout: 20) else {
                Self.say("no search")
                continue
            }
            field.typeText("welcome")
            // A way's first press after a launch is each way's in turn
            for number in 0..<18 where Date() < end {
                let way = Way.allCases[turn % Way.allCases.count]
                turn += number % 6 == 5 ? 2 : 1
                Self.attach(false)
                Thread.sleep(forTimeInterval: 2)
                let before = Self.log().count
                press(way, in: app)
                let became = Self.result(before)
                let first = number == 0 ? "first" : "later"
                tally["\(way.rawValue) \(first) \(became)", default: 0] += 1
                Self.say("KEY \(way.rawValue) \(first): \(became)")
                if became != "came" || launches == 1 {
                    Thread.sleep(forTimeInterval: 0.3)
                    for line in Self.log().dropFirst(before) { print("ATTACH     \(line)") }
                }
            }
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
}

private final class Stop: @unchecked Sendable { var now = false }
