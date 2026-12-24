import ObjectiveC
import XCTest

/// Probes, never to be merged: whether Command-? opens our Help, iPadOS's own Help menu or nothing, with a keyboard
/// that stays attached; and how many keys are lost that way and the present way
class KeyKeptCase: UITestCase {
    static let path = "/tmp/mudlet-key-probe.log"
    static let simulator = ProcessInfo.processInfo.environment["MUDLET_SIMULATOR_APP"] ?? "unknown"

    /// How a key is pressed
    enum Way: String {
        /// As main presses it: XCTest's F19, then typeKey, or a device event for a key alone
        case now
        /// The keyboard kept by the app and asked for before each key; typeKey with modifiers
        case keptTypeKey
        /// The same; the modifiers held by XCTest, the key a device event
        case keptHeld
        /// The same; the modifiers device events too, held longer, on threads of their own
        case keptEvents
        /// As keptEvents, but the keyboard is kept by the tests alone, from a thread of the runner's
        case runnerEvents
        /// The keyboard asked for by the tests alone, once before each key; typeKey with modifiers
        case runnerTypeKey

        var arguments: [String] {
            let kept = [Way.keptTypeKey, .keptHeld, .keptEvents].contains(self)
            return ["-keyProbe", "YES"] + (kept ? ["-keyKeep", "YES"] : [])
        }
    }

    struct Key {
        let name: String
        let usage: UInt32
        let text: String?
        let special: XCUIKeyboardKey?
        var flags: XCUIElement.KeyModifierFlags = []
    }

    static let command: UInt32 = 0xE3
    static let shift: UInt32 = 0xE1
    @MainActor static let help = Key(name: "Command-?", usage: 0x38, text: "?", special: nil, flags: .command)

    nonisolated static func say(_ text: String) {
        print(String(format: "KEYKEPT %.3f [Simulator.app %@] %@", Date().timeIntervalSince1970, simulator, text))
    }

    static func log() -> [String] {
        ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    @MainActor
    func press(_ key: Key, _ way: Way, in app: XCUIApplication) {
        if way == .now {
            if let text = key.text {
                app.pressKey(text, modifierFlags: key.flags)
            } else if let special = key.special {
                app.pressKey(special, modifierFlags: key.flags)
            }
            return
        }
        Keyboard.attach()
        Thread.sleep(forTimeInterval: 0.2)
        guard !key.flags.isEmpty else { return Keyboard.send(key.usage) }
        // The key for "?" is Shift and "/" on the simulator's keyboard
        let flags = key.text == "?" ? key.flags.union(.shift) : key.flags
        switch way {
        case .keptTypeKey, .runnerTypeKey:
            if let text = key.text {
                app.typeKey(text, modifierFlags: key.flags)
            } else if let special = key.special {
                app.typeKey(special, modifierFlags: key.flags)
            }
        case .keptHeld:
            XCUIElement.perform(withKeyModifiers: flags) { Keyboard.send(key.usage) }
        default:
            let done = DispatchGroup()
            for (flag, usage) in [(XCUIElement.KeyModifierFlags.command, Self.command), (.shift, Self.shift)]
            where flags.contains(flag) {
                done.enter()
                Thread.detachNewThread {
                    Keyboard.send(usage, for: 0.8)
                    done.leave()
                }
            }
            Thread.sleep(forTimeInterval: 0.3)
            Keyboard.send(key.usage)
            _ = done.wait(timeout: .now() + 10)
        }
    }

    /// Runs `body` with the runner asking for the keyboard five times a second, if this way does
    @MainActor
    func keeping(_ way: Way, _ body: @MainActor () -> Void) {
        let stop = Stop()
        if way == .runnerEvents {
            Thread.detachNewThread {
                while !stop.now {
                    Keyboard.attach()
                    Thread.sleep(forTimeInterval: 0.2)
                }
            }
        }
        body()
        stop.now = true
    }

    @MainActor
    func start(_ way: Way, game: Bool) -> XCUIApplication {
        let app = launch(way.arguments)
        if game {
            app.tapUncovered(listedGame(app, "Abandoned Realms"))
            XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 20))
        }
        return app
    }
}

final class HelpKeyProbe: KeyKeptCase {
    @MainActor
    private func ask(_ way: Way) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for game in [false, true] {
            keeping(way) {
                let app = start(way, game: game)
                let place = game ? "a game" : "the start screen"
                let about = app.navigationBars["Help and about"]
                for turn in 1...3 {
                    let before = Self.log().count
                    press(Self.help, way, in: app)
                    let end = Date().addingTimeInterval(5)
                    var ours = false
                    var menus: Set<String> = []
                    repeat {
                        ours = ours || about.exists
                        for menu in springboard.descendants(matching: .menuItem).allElementsBoundByIndex.prefix(12) {
                            menus.insert(menu.label)
                        }
                        if springboard.menus.count > 0 { menus.insert("a menu") }
                    } while !ours && Date() < end
                    screenshot(app, named: "help-\(way.rawValue)-\(game ? "game" : "start")-\(turn)")
                    if turn == 1 {
                        let shown = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                        shown.name = "help-screen-\(way.rawValue)-\(game ? "game" : "start")"
                        shown.lifetime = .keepAlways
                        add(shown)
                    }
                    Self.say(
                        "HELP \(way.rawValue) on \(place) \(turn): our Help \(ours ? "OPEN" : "no"), "
                            + "iPadOS's menus \(menus.isEmpty ? "none" : menus.sorted().joined(separator: "|"))")
                    for line in Self.log().dropFirst(before) { print("KEYKEPT     \(line)") }
                    // The end of whatever came
                    if ours { about.buttons["Done"].tap() } else { press(Self.escape, way, in: app) }
                    _ = about.waitForNonExistence(timeout: 5)
                }
                // That a menu's key with Command works here at all
                let before = Self.log().count
                press(game ? Self.find : Self.add, way, in: app)
                let came =
                    game
                    ? app.textFields["Search the game's text"].waitForExistence(timeout: 5)
                    : app.textFields["Name"].waitForExistence(timeout: 5)
                Self.say("CONTROL \(way.rawValue) on \(place): \(came ? "came" : "nothing")")
                for line in Self.log().dropFirst(before) { print("KEYKEPT     \(line)") }
                screenshot(app, named: "control-\(way.rawValue)-\(game ? "game" : "start")")
                app.terminate()
            }
        }
        // Kept, with its recording, only of a test that failed
        XCTFail("a probe, failed to keep its recording")
    }

    @MainActor static let escape = Key(name: "Escape", usage: 0x29, text: nil, special: .escape)
    @MainActor static let find = Key(name: "Command-F", usage: 0x09, text: "f", special: nil, flags: .command)
    @MainActor static let add = Key(name: "Command-N", usage: 0x11, text: "n", special: nil, flags: .command)

    @MainActor func testANow() { ask(.now) }
    @MainActor func testBKeptTypeKey() { ask(.keptTypeKey) }
    @MainActor func testCKeptHeld() { ask(.keptHeld) }
    @MainActor func testDKeptEvents() { ask(.keptEvents) }
}

/// The two other keys Help could have, each set as its key for the run: whether our Help opens, and what iOS does
final class HelpChoiceProbe: KeyKeptCase {
    @MainActor
    private func choose(_ name: String, _ key: Key) {
        for way in [Way.now, .keptHeld] {
            for place in ["the start screen", "a game", "a game, typing"] {
                let app = launch(way.arguments + ["-helpKey", name])
                if place != "the start screen" {
                    app.tapUncovered(listedGame(app, "Abandoned Realms"))
                    XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 20))
                }
                if place.hasSuffix("typing") {
                    app.textFields["Command"].tap()
                    Thread.sleep(forTimeInterval: 1)
                }
                let about = app.navigationBars["Help and about"]
                for turn in 1...(way == .now ? 5 : 3) {
                    let before = Self.log().count
                    press(key, way, in: app)
                    let ours = about.waitForExistence(timeout: 5)
                    if turn == 1 || !ours {
                        screenshot(app, named: "choice-\(name)-\(way.rawValue)-\(place)-\(turn)")
                    }
                    Self.say("CHOICE \(key.name) \(way.rawValue) on \(place) \(turn): our Help \(ours ? "OPEN" : "no")")
                    if !ours { for line in Self.log().dropFirst(before) { print("KEYKEPT     \(line)") } }
                    guard app.state == .runningForeground else {
                        Self.say("CHOICE \(key.name): the app left the screen")
                        break
                    }
                    if ours { about.buttons["Done"].tap() }
                    _ = about.waitForNonExistence(timeout: 5)
                }
                app.terminate()
            }
        }
        XCTFail("a probe, failed to keep its recording")
    }

    @MainActor
    func testShiftCommandH() {
        choose(
            "shift-command-h",
            Key(name: "Shift-Command-H", usage: 0x0B, text: "h", special: nil, flags: [.command, .shift]))
    }

    @MainActor
    func testCommandSlash() {
        choose("command-slash", Key(name: "Command-/", usage: 0x38, text: "/", special: nil, flags: .command))
    }
}

/// With Simulator.app's keyboard: from iPadOS's own Help menu, which Command-? opens, to our Help by keys alone, and
/// out of it again
final class HelpMenuProbe: KeyKeptCase {
    /// A key alone: as main presses it, F19 first, or a device event with nothing before it
    @MainActor
    private func alone(_ key: Key, plain: Bool, in app: XCUIApplication) {
        if plain { Keyboard.send(key.usage) } else { press(key, .now, in: app) }
        Thread.sleep(forTimeInterval: 1)
    }

    @MainActor
    private func command(_ key: Key, plain: Bool, in app: XCUIApplication) {
        if plain { app.typeKey(key.text!, modifierFlags: key.flags) } else { press(key, .now, in: app) }
        Thread.sleep(forTimeInterval: 1)
    }

    @MainActor
    private func eachPlace(_ body: @MainActor (XCUIApplication, Bool, Bool, String) -> Void) {
        for plain in [false, true] {
            for game in [false, true] {
                let app = start(.now, game: game)
                body(app, game, plain, "\(game ? "a game" : "the start screen"), \(plain ? "plain" : "as main") keys")
                app.terminate()
            }
        }
        XCTFail("a probe, failed to keep its recording")
    }

    /// Command-?, then `keys`: whether our Help is open after
    @MainActor
    private func through(_ name: String, _ keys: [Key]) {
        eachPlace { app, game, plain, place in
            command(Self.help, plain: plain, in: app)
            screenshot(app, named: "menu-\(name)-\(game)-\(plain)-1")
            for key in keys { alone(key, plain: plain, in: app) }
            let came = app.navigationBars["Help and about"].waitForExistence(timeout: 5)
            screenshot(app, named: "menu-\(name)-\(game)-\(plain)-2")
            Self.say("HELP then \(name) on \(place): our Help \(came ? "OPEN" : "no")")
            for line in Self.log() { print("KEYKEPT     \(line)") }
        }
    }

    @MainActor static let down = Key(name: "Down", usage: 0x51, text: nil, special: .downArrow)
    @MainActor static let enter = Key(name: "Return", usage: 0x28, text: nil, special: .return)
    @MainActor private static let typed = [("h", 0x0B), ("e", 0x08), ("l", 0x0F), ("p", 0x13)].map {
        Key(name: $0.0, usage: UInt32($0.1), text: $0.0, special: nil)
    }

    @MainActor func testADownReturn() { through("Down, Return", [Self.down, Self.enter]) }
    @MainActor func testBReturn() { through("Return", [Self.enter]) }
    @MainActor func testCTypedReturn() { through("help, Return", Self.typed + [Self.enter]) }
    @MainActor func testDTypedDownReturn() { through("help, Down, Return", Self.typed + [Self.down, Self.enter]) }

    /// Whether Command-N or Command-F works before Command-?, and after one Escape, two and three
    @MainActor
    func testEEscapes() {
        eachPlace { app, game, plain, place in
            let key = game ? HelpKeyProbe.find : HelpKeyProbe.add
            let field = game ? app.textFields["Search the game's text"] : app.textFields["Name"]
            func works() -> String {
                command(key, plain: plain, in: app)
                guard field.waitForExistence(timeout: 5) else { return "nothing" }
                if game {
                    alone(HelpKeyProbe.escape, plain: plain, in: app)
                } else {
                    app.buttons["Cancel"].firstMatch.tap()
                }
                return field.waitForNonExistence(timeout: 5) ? "works" : "works, stays open"
            }
            Self.say("CONTROL \(key.name) on \(place), before Command-?: \(works())")
            for escapes in 1...3 {
                command(Self.help, plain: plain, in: app)
                for _ in 1...escapes { alone(HelpKeyProbe.escape, plain: plain, in: app) }
                screenshot(app, named: "escapes-\(escapes)-\(game)-\(plain)")
                Self.say("CONTROL \(key.name) on \(place), after Command-? and \(escapes) Escape: \(works())")
            }
            for line in Self.log() { print("KEYKEPT     \(line)") }
        }
    }
}

final class KeyCountProbe: KeyKeptCase {
    @MainActor private static let keys = [
        HelpKeyProbe.find, HelpKeyProbe.escape,
        Key(name: "x", usage: 0x1B, text: "x", special: nil),
        Key(name: "Up", usage: 0x52, text: nil, special: .upArrow),
        Key(name: "Command-Down", usage: 0x51, text: nil, special: .downArrow, flags: .command),
    ]

    /// One launch, its game opened and `presses` keys pressed, each looked for in what UIKit was given
    @MainActor
    private func count(_ way: Way, presses: Int) {
        keeping(way) {
            let app = start(way, game: true)
            let field = app.textFields["Search the game's text"]
            var tally: [String: Int] = [:]
            for turn in 0..<presses {
                let key = Self.keys[turn % Self.keys.count]
                let before = Self.log().count
                let from = Date()
                press(key, way, in: app)
                let took = Date().timeIntervalSince(from)
                var result = "LOST"
                let end = Date().addingTimeInterval(3)
                repeat {
                    let lines = Self.log().dropFirst(before)
                    // "event 9 down flags 1048576 handleKeyUIEvent:" or "press 9 down flags 1048576 phase 0"
                    let downs = lines.map { $0.split(separator: " ").map(String.init) }.filter {
                        $0.count > 5 && ["event", "press"].contains($0[1]) && $0[2] == "\(key.usage)" && $0[3] == "down"
                    }
                    let held = downs.contains { (Int($0[5]) ?? 0) & 0x100000 != 0 }
                    if !downs.isEmpty { result = held == key.flags.contains(.command) ? "came" : "WRONG MODIFIERS" }
                    if result != "came" { Thread.sleep(forTimeInterval: 0.05) }
                } while result != "came" && Date() < end
                // What came of it, for the two that change the screen
                var effect = ""
                if key.name == "Command-F" {
                    effect = field.waitForExistence(timeout: 2) ? ", opened" : ", NOT OPENED"
                } else if key.name == "Escape" {
                    effect = field.waitForNonExistence(timeout: 2) ? ", closed" : ", NOT CLOSED"
                }
                tally[result, default: 0] += 1
                Self.say(
                    "KEY \(way.rawValue) \(turn + 1) \(key.name): \(result)\(effect), "
                        + String(format: "pressed in %.2f s", took))
                if result != "came" || effect.contains("NOT") {
                    for line in Self.log().dropFirst(before) { print("KEYKEPT     \(line)") }
                }
            }
            let gone = Self.log().filter { $0.contains("GCKeyboardDidDisconnect") }.count
            Self.say("COUNT \(way.rawValue) \(tally) of \(presses), the keyboard gone \(gone) times")
            app.terminate()
        }
    }

    /// Each way over a few presses, to choose which to count
    @MainActor
    func testPilot() {
        for way in [Way.now, .keptTypeKey, .keptHeld, .keptEvents, .runnerEvents] { count(way, presses: 20) }
    }

    /// The present way and the two others in turn, launch by launch, so that a slow spell of the Mac takes all three
    @MainActor
    private func compare() {
        for _ in 1...4 {
            for each in [Way.now, .keptTypeKey, .runnerTypeKey] { count(each, presses: 10) }
        }
    }

    @MainActor func testCompare1() { compare() }
    @MainActor func testCompare2() { compare() }
    @MainActor func testCompare3() { compare() }
    @MainActor func testCompare4() { compare() }
    @MainActor func testCompare5() { compare() }
    @MainActor func testCompare6() { compare() }
    @MainActor func testCompare7() { compare() }
    @MainActor func testCompare8() { compare() }
}

final class Stop: @unchecked Sendable { var now = false }

/// The simulator's keyboard, from any thread
enum Keyboard {
    nonisolated static func attach() {
        typealias Attach = @convention(c) (Bool, UInt32) -> Void
        guard
            let kit = dlopen("/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices", RTLD_NOW),
            let found = dlsym(kit, "GSEventSetHardwareKeyboardAttached")
        else { return KeyKeptCase.say("cannot attach") }
        unsafeBitCast(found, to: Attach.self)(true, 0)
    }

    nonisolated static func send(_ usage: UInt32, for duration: Double = 0.05) {
        guard let events: AnyClass = NSClassFromString("XCDeviceEvent"),
            let make = class_getClassMethod(events, NSSelectorFromString("deviceEventWithPage:usage:duration:")),
            let send = class_getInstanceMethod(XCUIDevice.self, NSSelectorFromString("performDeviceEvent:error:")),
            let shared = class_getClassMethod(XCUIDevice.self, NSSelectorFromString("sharedDevice"))
        else { return KeyKeptCase.say("no device events") }
        typealias Make = @convention(c) (AnyClass, Selector, UInt32, UInt32, Double) -> Unmanaged<AnyObject>?
        typealias Send = @convention(c) (AnyObject, Selector, AnyObject, UnsafeMutableRawPointer?) -> Bool
        typealias Shared = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>
        let device = unsafeBitCast(method_getImplementation(shared), to: Shared.self)(
            XCUIDevice.self, method_getName(shared)
        ).takeUnretainedValue()
        let made = unsafeBitCast(method_getImplementation(make), to: Make.self)(
            events, method_getName(make), 0x07, usage, duration)
        guard let event = made?.takeUnretainedValue() else { return }
        if !unsafeBitCast(method_getImplementation(send), to: Send.self)(device, method_getName(send), event, nil) {
            KeyKeptCase.say("the device event for \(usage) failed")
        }
    }
}
