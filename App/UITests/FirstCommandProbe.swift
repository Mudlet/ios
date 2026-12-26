import ObjectiveC
import XCTest

/// A probe, never to be merged: how often each way of pressing a key loses the first ones after a launch, with a text
/// field focused, launch by launch in turn, on a simulator as it is and on one slowed down
final class FirstCommandProbe: UITestCase {
    private enum Way: String, CaseIterable {
        /// As main: detached at the launch, F19, then the key
        case f19
        /// F19 with no detach at the launch
        case f19Left
        /// `lastingKeyboard`, as main has it
        case kept
        /// Detached at the launch; the runner attaches the keyboard once before each key
        case asked

        var arguments: [String] {
            switch self {
            case .f19, .asked: []
            case .f19Left: ["-leaveHardwareKeyboard", "YES"]
            case .kept: UITestCase.lastingKeyboard
            }
        }
    }

    private static let path = "/tmp/mudlet-key-probe.log"

    private static func say(_ text: String) {
        print(String(format: "FIRSTKEY %.3f %@", Date().timeIntervalSince1970, text))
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

    /// Whether `came` turned true, after `press`
    @MainActor
    private func press(
        _ name: String, _ way: Way, _ round: String, came: () -> Bool, _ press: () -> Void
    ) -> Bool {
        let before = Self.log().count
        let from = Date()
        press()
        let took = Date().timeIntervalSince(from)
        let end = Date().addingTimeInterval(8)
        var done = came()
        while !done && Date() < end { done = came() }
        Self.say("KEY \(way.rawValue) \(round) \(name): \(done ? "came" : "LOST"), "
            + String(format: "pressed in %.2f s, seen by %.2f", took, Date().timeIntervalSince(from)))
        if !done { for line in Self.log().dropFirst(before) { print("FIRSTKEY     \(line)") } }
        return done
    }

    @MainActor
    private func command(_ key: String, _ way: Way, in app: XCUIApplication) {
        guard way == .asked else { return app.pressKey(key, modifierFlags: .command) }
        Self.attach()
        Thread.sleep(forTimeInterval: 0.5)
        app.typeKey(key, modifierFlags: .command)
    }

    @MainActor
    private func launchOnce(_ way: Way, _ round: String, logged: Bool, tally: inout [String: Int]) {
        let app = launch(way.arguments + (logged ? ["-keyProbe", "YES"] : []))
        defer { app.terminate() }
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        guard app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 30) else {
            return Self.say("no game")
        }
        for answer in ["Ann\n", "secret\n"] {
            let line = app.textFields["Command"].exists ? app.textFields["Command"] : app.secureTextFields["Password"]
            line.tap()
            line.typeText(answer)
        }
        let line = app.textFields["Command"]
        guard line.waitForExistence(timeout: 20) else { return Self.say("no line") }
        line.tap()
        line.typeText("look under")
        let field = app.textFields["Search the game's text"]
        let find = press("Command-F", way, round, came: { field.exists }) { command("f", way, in: app) }
        tally["\(way.rawValue) Command-F \(find ? "came" : "LOST")", default: 0] += 1
        if !find {
            Self.say("the line holds \(line.value ?? "nothing")")
            screenshot(app, named: "lost-\(way.rawValue)-\(round)-find")
            app.buttons["Game"].tap()
            app.buttons["Search the text"].tap()
        }
        guard field.waitForExistence(timeout: 20) else { return Self.say("no search") }
        field.typeText("welcome")
        let found = app.staticTexts["Found"]
        let next = press("Command-G", way, round, came: { found.exists }) { command("g", way, in: app) }
        tally["\(way.rawValue) Command-G \(next ? "came" : "LOST")", default: 0] += 1
        if !next {
            Self.say("the search holds \(field.value ?? "nothing")")
            screenshot(app, named: "lost-\(way.rawValue)-\(round)-next")
        }
        let end = app.staticTexts["No more above"]
        if next {
            let again = press("Command-G again", way, round, came: { end.exists }) { command("g", way, in: app) }
            tally["\(way.rawValue) again \(again ? "came" : "LOST")", default: 0] += 1
        }
    }

    /// Launches each way in turn for some 12 minutes, short of the 15 at which a test is ended
    @MainActor
    private func compare(_ part: Int, slowed: Bool) {
        continueAfterFailure = true
        let stop = Stop()
        if slowed {
            for _ in 0..<ProcessInfo.processInfo.activeProcessorCount {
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
            // Each way after each other one, in time
            let ways = Way.allCases
            let way = ways[(turn + turn / ways.count) % ways.count]
            launchOnce(
                way, "\(slowed ? "slowed" : "plain")-\(part)-\(turn)", logged: (turn / ways.count) % 2 == 0,
                tally: &tally)
            turn += 1
        }
        for (name, count) in tally.sorted(by: { $0.key < $1.key }) {
            Self.say("COUNT \(slowed ? "slowed" : "plain") \(name) \(count)")
        }
        XCTFail("a probe, failed to keep its recording")
    }

    @MainActor func testA1() { compare(0, slowed: true) }
    @MainActor func testA2() { compare(1, slowed: false) }
    @MainActor func testB1() { compare(2, slowed: true) }
    @MainActor func testB2() { compare(3, slowed: false) }
    @MainActor func testC1() { compare(4, slowed: true) }
    @MainActor func testC2() { compare(5, slowed: true) }
    @MainActor func testD1() { compare(6, slowed: true) }
    @MainActor func testD2() { compare(7, slowed: false) }
}

private final class Stop: @unchecked Sendable { var now = false }
