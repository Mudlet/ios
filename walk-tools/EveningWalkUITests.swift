import Network
import XCTest

/// A town of 6 by 6 rooms that never falls silent: what it sent and got is counted, so a walk can say what was lost
final class LivingGame: @unchecked Sendable {
    private let queue = DispatchQueue(label: "game")
    private var listener: NWListener!
    private var line: NWConnection?
    private var timer: DispatchSourceTimer?
    private var half = Data()
    private var n = 0, room = 15, rats = 0, kicks = 0, connections = 0, tells = 0
    private var acks: [Int: Int] = [:]
    private var commands: [(String, Date)] = []
    private var rate = 2.0
    private var down = false
    private(set) var port: UInt16 = 0

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [self] new in
            connections += 1
            if down { new.cancel(); return }
            line?.cancel(); line = new; half = Data()
            new.start(queue: queue)
            read(new)
            send(new, [255, 251, 201])
            say("Welcome to the Town. Connection \(connections).")
            queue.asyncAfter(deadline: .now() + 1) { [self] in where_() }
        }
        listener.start(queue: queue)
        _ = ready.wait(timeout: .now() + 10)
        port = listener.port?.rawValue ?? 0
        pace(2)
    }

    func pace(_ to: Double) {
        queue.async { [self] in
            rate = to; timer?.cancel()
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 1 / to, repeating: 1 / to); t.setEventHandler { [self] in tick() }; t.resume(); timer = t
        }
    }
    func drop(downFor: TimeInterval) {
        queue.async { [self] in
            down = downFor > 0; line?.cancel(); line = nil
            queue.asyncAfter(deadline: .now() + downFor) { [self] in down = false }
        }
    }
    func stop() { queue.sync { timer?.cancel(); listener.cancel(); line?.cancel() } }
    var at: Int { queue.sync { room } }
    func got(_ command: String, since: Date) -> TimeInterval? {
        queue.sync { commands.last { $0.0 == command && $0.1 >= since }?.1.timeIntervalSince(since) }
    }
    var summary: String {
        queue.sync {
            let lost = acks.isEmpty ? [] : (acks.keys.min()!...max(acks.keys.min()!, n - 5)).filter { acks[$0] == nil }
            return "sent \(n), acked \(acks.count), twice \(acks.values.filter { $0 > 1 }.count), not acked \(lost.count) \(Self.runs(lost)), "
                + "rats \(rats), kicks \(kicks), tells \(tells), connections \(connections), room \(room), up \(line != nil)"
        }
    }
    static func runs(_ of: [Int]) -> String {
        var out: [String] = [], first: Int?, last = 0
        for i in of { if let f = first, i != last + 1 { out.append("\(f)-\(last)"); first = i }; if first == nil { first = i }; last = i }
        if let first { out.append("\(first)-\(last)") }
        return out.prefix(12).joined(separator: ",")
    }

    private func tick() {
        guard line != nil else { return }
        n += 1
        if n % 10 == 0 { rats += 1; say("[\(n)] A rat attacks you!") }
        else if n % 37 == 0 { tells += 1; say("[\(n)] Bob tells you, 'are you there?'") }
        else { say("[\(n)] \u{1b}[3\(1 + n % 7)mThe wind\u{1b}[0m moves the leaves about the square, and somebody passes with a cart.") }
        if n % 5 == 0, let line { send(line, Array("HP: 100 MP: 50> ".utf8) + [255, 249]) }
    }
    private func say(_ text: String) { if let line { send(line, Array((text + "\r\n").utf8)) } }
    private func send(_ to: NWConnection, _ bytes: [UInt8]) { to.send(content: Data(bytes), completion: .contentProcessed { _ in }) }
    private func where_() {
        guard let line else { return }
        let info = #"Room.Info {"num":\#(room),"name":"Room \#(room)"}"#
        send(line, [255, 250, 201] + Array(info.utf8) + [255, 240])
        say("You are in room \(room).")
    }
    private func read(_ from: NWConnection) {
        from.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, over, error in
            if let data { half.append(data) }
            while let at = half.firstIndex(of: 10) {
                let raw = Array(half[half.startIndex..<at]); half = Data(half[(at + 1)...])
                handle(Self.text(raw))
            }
            if over || error != nil { if line === from { line = nil }; return }
            read(from)
        }
    }
    private static func text(_ raw: [UInt8]) -> String {
        var out: [UInt8] = [], i = 0
        while i < raw.count {
            if raw[i] == 255, i + 1 < raw.count {
                if raw[i + 1] == 250 { while i + 1 < raw.count, !(raw[i] == 255 && raw[i + 1] == 240) { i += 1 }; i += 2 }
                else { i += raw[i + 1] >= 251 ? 3 : 2 }
            } else { if raw[i] >= 32 { out.append(raw[i]) }; i += 1 }
        }
        return String(decoding: out, as: UTF8.self)
    }
    private func handle(_ said: String) {
        if said.hasPrefix("ack "), let k = Int(said.dropFirst(4)) { acks[k, default: 0] += 1; return }
        commands.append((said, Date()))
        let x = (room - 1) % 6, y = (room - 1) / 6
        switch said {
        case "kick rat": kicks += 1; say("You kick the rat.")
        case "n" where y > 0: room -= 6; where_()
        case "s" where y < 5: room += 6; where_()
        case "w" where x > 0: room -= 1; where_()
        case "e" where x < 5: room += 1; where_()
        case "n", "s", "w", "e": say("No way there.")
        case "look": where_()
        case "": break
        default: say("You said: \(said)")
        }
    }
}

@_silgen_name("proc_listallpids") private func listPids(_ to: UnsafeMutableRawPointer?, _ size: Int32) -> Int32
@_silgen_name("proc_name") private func pidName(_ pid: Int32, _ to: UnsafeMutableRawPointer, _ size: UInt32) -> Int32
@_silgen_name("proc_pid_rusage") private func pidUsage(_ pid: Int32, _ flavor: Int32, _ to: UnsafeMutableRawPointer) -> Int32

// A walk of one long evening, to look at: never merged. It fails at its end, as only a failure's log is kept
final class EveningWalkUITests: UITestCase {
    private var app: XCUIApplication!
    private var server: LivingGame!
    private var shot = 0
    private var prefix = "evening"
    private var game = "Evening"
    private let began = Date()

    /// The app's memory in MB and CPU seconds
    private func usage() -> String {
        var pids = [Int32](repeating: 0, count: 8192)
        let count = Int(listPids(&pids, Int32(pids.count * 4)))
        for pid in pids.prefix(max(0, count)) where pid > 0 {
            var name = [UInt8](repeating: 0, count: 256)
            guard pidName(pid, &name, 256) > 0, String(decoding: name.prefix { $0 != 0 }, as: UTF8.self) == "Mudlet" else { continue }
            var info = [UInt64](repeating: 0, count: 64)
            guard pidUsage(pid, 0, &info) == 0 else { continue }
            var base = mach_timebase_info_data_t(); mach_timebase_info(&base)
            let cpu = Double(info[2] + info[3]) * Double(base.numer) / Double(base.denom) / 1e9
            return "pid \(pid), \(info[9] / 1_048_576) MB, cpu \(Int(cpu)) s"
        }
        return "no process"
    }
    private func note(_ what: String) {
        print("WALK evening +\(Int(Date().timeIntervalSince(began)))s \(what): \(usage()); \(server.summary)")
    }

    @MainActor private func see(_ what: String) {
        shot += 1
        Thread.sleep(forTimeInterval: 1)
        screenshot(app, named: String(format: "walk-%@-%02d-%@", prefix, shot, what))
        var said: [String] = []
        func gather(_ at: any XCUIElementSnapshot) {
            if [.button, .switch, .textField, .cell].contains(at.elementType), at.label.count > 1, said.last != at.label { said.append(at.label) }
            at.children.forEach(gather)
        }
        if let now = try? app.snapshot() { gather(now) }
        said = Array(said.prefix(60))
        print("WALK \(prefix) \(shot) \(what): \(said.joined(separator: " | "))")
    }

    @MainActor private func start(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    @discardableResult
    @MainActor private func tap(_ element: XCUIElement, _ what: String, wait: TimeInterval = 5) -> Bool {
        guard element.waitForExistence(timeout: wait) else {
            print("WALK \(prefix): no \(what)")
            see("missing-\(what)")
            return false
        }
        Thread.sleep(forTimeInterval: 1)
        if !element.showing(in: app) { scrollEitherWay(to: element, in: app) }
        element.poke()
        return true
    }

    @MainActor private func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }


    @MainActor private func send(_ command: String) {
        for _ in 0..<3 where button("Close the password field").exists {
            button("Close the password field").poke()
            Thread.sleep(forTimeInterval: 2)
        }
        let input = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        input.poke()
        app.keys(command + "\n")
        Thread.sleep(forTimeInterval: 2)
        see("sent-\(command.prefix(12))")
    }

    /// Into a menu of the game's bar for label, where it is not on the bar itself
    @MainActor private func fromGame(_ label: String) {
        if button(label).waitForExistence(timeout: 3), button(label).showing(in: app) { button(label).poke(); return }
        if button("Hide the keyboard").exists { button("Hide the keyboard").poke(); Thread.sleep(forTimeInterval: 1) }
        for menu in ["More", "Extensions", "Game"] where button(menu).exists {
            button(menu).poke()
            Thread.sleep(forTimeInterval: 1)
            see("menu-\(menu)")
            for _ in 0..<3 where button(label).exists && !button(label).showing(in: app) { button("Search the text").swipeUp() }
            if button(label).exists { button(label).poke(); return }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.9)).tap()
        }
        print("WALK \(prefix): \(label) nowhere")
    }

    @MainActor private func add(_ name: String) {
        if button("New Toolbar").exists {
            tap(button("New Toolbar"), "new-toolbar")
        } else {
            tap(button("Add"), "add")
            tap(button("New Item"), "new-item")
        }
        let field = app.alerts.textFields.firstMatch
        for k in 0..<4 where !field.waitForExistence(timeout: 5) {
            print("WALK \(prefix): New Item did nothing, time \(k + 1), still up: \(button("New Item").exists)")
            see("new-item-nothing")
            if button("New Item").exists { button("New Item").poke() } else { tap(button("Add"), "add"); tap(button("New Item"), "new-item") }
        }
        app.keys(name)
        see("naming")
        app.alerts.buttons["Add"].poke()
        _ = app.textFields["Name"].waitForExistence(timeout: 5)
        see("new-page")
    }

    @MainActor private func type(_ text: String, into label: String) {
        let field = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ AND (elementType == 49 OR elementType == 52)", label)
        ).firstMatch
        guard field.waitForExistence(timeout: 5) || { scrollTo(field, in: app); return field.exists }() else {
            print("WALK \(prefix): no field \(label)")
            see("missing-field-\(label)")
            return
        }
        if !field.showing(in: app) { scrollEitherWay(to: field, in: app) }
        field.poke()
        app.keys(text)
        print("WALK \(prefix): \(label) holds \(field.value ?? "nothing")")
        see("typed-\(label)")
    }

    @MainActor private func apply() {
        tap(button("Apply"), "apply")
        see("applied")
    }

    @MainActor private func toGame() {
        for _ in 0..<4 where !button("Done").exists || app.keyboards.buttons["Done"].exists {
            app.navigationBars.buttons.element(boundBy: 0).poke()
        }
        tap(app.navigationBars.buttons["Done"], "done")
        see("game")
    }


    /// Types a command nobody has sent, and how long the game waited for it from the return key
    @MainActor private func timed(_ what: String) {
        let word = "echo t\(Int(Date().timeIntervalSince(began)))"
        let input = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        guard input.waitForExistence(timeout: 5) else { see("no-input"); return }
        input.poke()
        app.keys(word)
        let asked = Date()
        app.keys("\n")
        let typed = Date().timeIntervalSince(asked)
        var took: TimeInterval?
        for _ in 0..<50 where took == nil { took = server.got(word, since: asked); if took == nil { Thread.sleep(forTimeInterval: 0.1) } }
        print("WALK evening command \(what): reached the game after \(took.map { String(format: "%.2f", $0) } ?? "never"), typed in \(String(format: "%.2f", typed))")
        if took == nil { see("command-lost-\(what)") }
    }

    /// The newest of the game's numbered lines on the screen, against the last it sent
    @MainActor private func ends(_ what: String) {
        guard let now = try? app.snapshot() else { return }
        var newest = -1
        let screen = app.frame
        func gather(_ at: any XCUIElementSnapshot) {
            if screen.contains(CGPoint(x: at.frame.midX, y: at.frame.midY)), at.label.hasPrefix("["),
                let n = Int(at.label.dropFirst().prefix { $0 != "]" }) { newest = max(newest, n) }
            at.children.forEach(gather)
        }
        gather(now)
        print("WALK evening ends \(what): shows \(newest) of \(server.summary.prefix(12)), jump \(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Jump to'")).firstMatch.exists)")
    }

    @MainActor private func lua(_ code: String) {
        let input = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        input.poke(); app.keys("lua " + code + "\n"); Thread.sleep(forTimeInterval: 2)
    }

    @MainActor private func toMap() -> Bool {
        fromGame("Map")
        return app.buttons["Map file"].waitForExistence(timeout: 5)
    }

    @MainActor private func walks(_ times: Int, _ what: String) {
        guard toMap() else { see("no-map"); return }
        let ways: [(CGFloat, CGFloat)] = [(0.75, 0.5), (0.25, 0.5), (0.5, 0.62), (0.5, 0.38), (0.75, 0.62), (0.25, 0.38)]
        for k in 0..<times {
            let from = server.at
            let (x, y) = ways[k % ways.count]
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
            let walk = button("Walk here")
            guard walk.waitForExistence(timeout: 3) else {
                print("WALK evening \(what) \(k): no room at \(x) \(y), from \(from)")
                if k < 3 { see("\(what)-no-room") }
                continue
            }
            let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Room '")).allElementsBoundByIndex.map(\.label)
            walk.poke()
            Thread.sleep(forTimeInterval: 3)
            print("WALK evening \(what) \(k): from \(from) to \(title), at \(server.at)")
            if k < 3 { see("\(what)-walked") }
            if button("Close the room").exists { button("Close the room").poke() }
        }
        see("\(what)-map")
        for _ in 0..<2 where !app.textViews.firstMatch.exists && !app.textFields.firstMatch.exists {
            if app.buttons["Map"].firstMatch.exists { app.buttons["Map"].firstMatch.poke() }
        }
    }

    /// The changes the app says its screens are made again for (changes_probe.py), since the last asked
    private static func changes(_ what: String) {
        let path = "/tmp/mudlet-changes.log"
        let all = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        var counts: [String: Int] = [:]
        for line in all.split(separator: "\n") { counts[String(line.prefix(150)), default: 0] += 1 }
        for (line, count) in counts.sorted(by: { $0.value > $1.value }).prefix(14) { print("WALK changes \(what): \(count) x \(line)") }
        truncate(path, 0)
    }

    @MainActor private func begin() throws {
        continueAfterFailure = true
        server = try LivingGame()
        app = XCUIApplication()
        app.launchArguments += Self.noNotificationsExplanation + Self.noGameTour + Self.noCallouts + ["-walkFolder", "YES"] + Self.reset
        app.launch()
        _ = app.navigationBars.firstMatch.waitForExistence(timeout: 30)
        try openGame()
    }

    @MainActor private func openGame() throws {
        addAGame(app)
        for _ in 0..<4 where !app.keyboards.firstMatch.exists { app.textFields["Name"].poke(); Thread.sleep(forTimeInterval: 1) }
        app.keys(game)
        let portField = app.textFields["Port"]
        portField.poke()
        portField.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        let shown = portField.value as? String ?? ""
        app.keys(String(repeating: XCUIKeyboardKey.delete.rawValue, count: shown.count) + String(server.port))
        enter("127.0.0.1", in: app.textFields["Address"])
        app.buttons["Save"].poke()
        let row = profileRow(app, game)
        _ = row.waitForExistence(timeout: 30)
        row.poke()
        Thread.sleep(forTimeInterval: 10)
    }

    @MainActor private func taps(
        _ what: String, opens: String, item: () -> String, worked: () -> Bool, after: () -> Void
    ) { taps(what, opens: { opens }, item: item, worked: worked, after: after) }

    @MainActor private func taps(
        _ what: String, opens: () -> String, item: () -> String, worked: () -> Bool, after: () -> Void
    ) {
        var lost = 0, tried = 0
        for k in 0..<8 {
            button(opens()).poke()
            let choice = button(item())
            guard choice.waitForExistence(timeout: 5) else { print("WALK menus \(what) \(k): no menu"); see("no-menu"); continue }
            Thread.sleep(forTimeInterval: 1)
            tried += 1
            choice.poke()
            if worked() { after() } else {
                lost += 1; print("WALK menus \(what) \(k): lost at \(Date())"); if lost == 1 { see("lost") }
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.95)).tap()
            }
            Thread.sleep(forTimeInterval: 1.5)
        }
        print("WALK menus \(what): \(lost) of \(tried) taps lost")
        Self.changes(what)
    }

    @MainActor func testMenusWhileTextComes() throws {
        prefix = "menus"
        try begin()
        defer { server.stop() }
        see("playing")
        for rate in [8.0] {
            server.pace(rate)
            Self.changes("before")
            print("WALK menus at \(Date()) idle \(rate): \(usage())"); Thread.sleep(forTimeInterval: 20); print("WALK menus idle ends: \(usage())")
            Self.changes("the game shown for 20 s at \(rate) a second")
            var lost = 0
            for k in 0..<8 {
                button("Game").poke()
                let options = button("Game options")
                guard options.waitForExistence(timeout: 5) else { print("WALK menus: no menu"); continue }
                Thread.sleep(forTimeInterval: 1)
                options.poke()
                if !app.switches.firstMatch.waitForExistence(timeout: 6) {
                    lost += 1; print("WALK menus game \(k): lost at \(Date())"); if lost == 1 { see("game-lost") }
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.95)).tap(); Thread.sleep(forTimeInterval: 1)
                } else { app.navigationBars.buttons["Done"].firstMatch.poke(); Thread.sleep(forTimeInterval: 2) }
            }
            print("WALK menus game at \(rate) a second: \(lost) of 8 taps lost")
            Self.changes("the game's menu")
            fromGame("Scripts of \(game)")
            tap(app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Aliases'")).firstMatch, "aliases")
            Thread.sleep(forTimeInterval: 2); Self.changes("into the library"); Thread.sleep(forTimeInterval: 20)
            Self.changes("the library shown for 20 s at \(rate) a second")
            lost = 0
            for k in 0..<8 {
                button("Add").poke()
                let item = button("New Item")
                guard item.waitForExistence(timeout: 5) else { print("WALK menus: no menu"); continue }
                Thread.sleep(forTimeInterval: 1)
                item.poke()
                if !app.alerts.firstMatch.waitForExistence(timeout: 6) {
                    lost += 1; print("WALK menus library \(k): lost at \(Date())"); if lost == 1 { see("library-lost") }
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.95)).tap(); Thread.sleep(forTimeInterval: 1)
                } else { app.alerts.buttons["Cancel"].poke(); Thread.sleep(forTimeInterval: 1) }
            }
            print("WALK menus library at \(rate) a second: \(lost) of 8 taps lost")
            Self.changes("the library's menu")
            toGame()
        }
        // The page of an item, and the map's own bar
        server.pace(8)
        fromGame("Scripts of \(game)")
        tap(app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Aliases'")).firstMatch, "aliases")
        add("Probe")
        taps("item page", opens: "More", item: { "Move to…" }, worked: { self.app.staticTexts["Move “Probe”"].waitForExistence(timeout: 6) || self.app.navigationBars["Move “Probe”"].exists }) {
            self.app.navigationBars.buttons["Cancel"].firstMatch.poke()
        }
        toGame()
        lua(#"function town() if table.size(getRooms())>0 then return end local a=addAreaName("Town") for i=1,36 do addRoom(i) setRoomArea(i,a) setRoomName(i,"Room "..i) setRoomCoordinates(i,(i-1)%6,-math.floor((i-1)/6),0) end for i=1,36 do if (i-1)%6<5 then setExit(i,i+1,"e") setExit(i+1,i,"w") end if i<31 then setExit(i,i+6,"s") setExit(i+6,i,"n") end end updateMap() end town()"#)
        lua(#"local w=addAreaName("Wild") addRoom(99) setRoomArea(99,w) setRoomCoordinates(99,0,0,0) centerview(15)"#)
        if toMap() {
            see("map-bar")
            var here = "Town"
            taps("map's areas", opens: { "Area: " + here }, item: { here == "Town" ? "Wild" : "Town" }, worked: {
                let to = here == "Town" ? "Wild" : "Town"
                guard self.button("Area: " + to).waitForExistence(timeout: 6) else { return false }
                here = to; return true
            }) {}
            app.buttons["Map"].firstMatch.poke()
        } else { see("no-map") }

        // The same from another game in front, this one's text coming behind it
        let first = server!
        first.pace(4)
        backToList(app); Thread.sleep(forTimeInterval: 2)
        server = try LivingGame(); game = "Morning"
        defer { first.stop() }
        try openGame()
        server.pace(0.0001); Thread.sleep(forTimeInterval: 3)
        see("morning"); Self.changes("before the other game's"); Thread.sleep(forTimeInterval: 20); Self.changes("another game's text for 20 s")
        var lost = 0
        for k in 0..<8 {
            button("Game").poke()
            let options = button("Game options")
            guard options.waitForExistence(timeout: 5) else { print("WALK menus: no menu"); continue }
            Thread.sleep(forTimeInterval: 1)
            options.poke()
            if !app.switches.firstMatch.waitForExistence(timeout: 6) {
                lost += 1; print("WALK menus behind \(k): lost at \(Date())"); if lost == 1 { see("behind-lost") }
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.95)).tap(); Thread.sleep(forTimeInterval: 1)
            } else { app.navigationBars.buttons["Done"].firstMatch.poke(); Thread.sleep(forTimeInterval: 2) }
        }
        print("WALK menus with another game's text: \(lost) of 8 taps lost")
        XCTFail("the end: read the log")
    }

    @MainActor func testAnEvening() throws {
        try begin()
        defer { server.stop() }
        see("playing")
        for (name, rate) in [("silence", 0.0001), ("two-a-second", 2), ("thirty-a-second", 30)] {
            server.pace(rate)
            Thread.sleep(forTimeInterval: 3)
            print("WALK evening at \(Date())"); note("idle \(name) begins"); Thread.sleep(forTimeInterval: 40); note("idle \(name) ends")
        }
        server.pace(2)
        timed("first")

        // A trigger and an alias by hand, the text coming all the while
        for (kind, name, pattern, field, does) in [
            ("Triggers", "Rats", "A rat attacks", "Text to match", "kick rat"), ("Aliases", "Look about", "^lk$", "Pattern", "look"),
        ] {
            fromGame("Scripts of \(game)")
            tap(app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", kind)).firstMatch, kind)
            add(name)
            type(pattern, into: field)
            type(does, into: "Command")
            apply()
            toGame()
        }
        note("trigger and alias made")
        app.keys("lk\n")
        lua(#"permRegexTrigger("Ack","",{[[^\[(\d+)\]]]},[[send("ack "..matches[2],false)]])"#)
        lua(#"function town() if table.size(getRooms())>0 then return end local a=addAreaName("Town") for i=1,36 do addRoom(i) setRoomArea(i,a) setRoomName(i,"Room "..i) setRoomCoordinates(i,(i-1)%6,-math.floor((i-1)/6),0) end for i=1,36 do if (i-1)%6<5 then setExit(i,i+1,"e") setExit(i+1,i,"w") end if i<31 then setExit(i,i+6,"s") setExit(i+6,i,"n") end end updateMap() end town()"#)
        lua(#"permScript("Mapper","",[[function mapper() centerview(tonumber(gmcp.Room.Info.num)) end registerAnonymousEventHandler("gmcp.Room.Info","mapper") mudlet=mudlet or {} mudlet.mapper_script=true function doSpeedWalk() for _,d in ipairs(speedWalkDir) do send(d) end end]])"#)
        lua(#"echo("rooms "..table.size(getRooms()).."\n") send("look")"#)
        see("made"); note("mapper made")
        walks(8, "walk")
        note("walked"); timed("after-walks")

        // About the app and back, over and over
        for k in 0..<6 {
            fromGame("Scripts of \(game)")
            Thread.sleep(forTimeInterval: 1)
            tap(app.navigationBars.buttons["Done"], "done")
            fromGame("Settings")
            Thread.sleep(forTimeInterval: 1)
            if k == 0 { see("settings") }
            tap(app.navigationBars.buttons["Done"], "done")
            Thread.sleep(forTimeInterval: 1)
            if k == 0 || k == 5 { note("round \(k)") }
        }
        see("after-rounds"); timed("after-rounds")

        // Away for a moment, then for longer
        for away in [15.0, 240.0] {
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: away)
            note("away \(Int(away))")
            app.activate()
            Thread.sleep(forTimeInterval: 2)
            see("back-\(Int(away))")
            Thread.sleep(forTimeInterval: 10)
            see("back-\(Int(away))-later"); note("back \(Int(away))"); timed("back-\(Int(away))")
        }

        // The game goes, at once back and then for half a minute
        for down in [0.0, 30.0, 0.0, 5.0, 0.0] {
            server.drop(downFor: down)
            Thread.sleep(forTimeInterval: 3)
            see("dropped-\(Int(down))"); ends("dropped \(Int(down))")
            Thread.sleep(forTimeInterval: down + 12)
            see("dropped-\(Int(down))-later"); note("dropped \(Int(down))")
            let again = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reconnect' OR label BEGINSWITH 'Connect'")).firstMatch
            if !server.summary.contains("up true"), again.exists { again.poke(); Thread.sleep(forTimeInterval: 5); see("reconnected") }
            if !server.summary.contains("up true") {
                print("WALK evening: Reconnect did not"); if button("Map file").exists { app.buttons["Map"].firstMatch.poke() }
                fromGame("Reconnect to \(game)"); Thread.sleep(forTimeInterval: 6); see("reconnected-by-menu")
            }
            ends("reconnected"); timed("dropped-\(Int(down))")
        }

        // Hours of text in a quarter of one: 27,000 lines
        server.pace(30)
        for k in 0..<5 {
            Thread.sleep(forTimeInterval: 170)
            note("hours \(k)"); ends("hours \(k)"); timed("hours-\(k)")
        }
        server.pace(2)
        Thread.sleep(forTimeInterval: 5)
        see("after-hours")
        if button("Map file").exists { app.buttons["Map"].firstMatch.poke() }
        app.swipeDown(); app.swipeDown()
        ends("scrolled back"); see("scrolled-back")
        Thread.sleep(forTimeInterval: 3)
        see("scrolled-back-still")
        walks(6, "late")
        note("late walks"); timed("late")
        fromGame("Scripts of \(game)")
        tap(app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Triggers'")).firstMatch, "triggers")
        see("late-triggers")
        toGame()

        // Closed from the switcher's side, and opened again
        relaunchKeepingState(app)
        Thread.sleep(forTimeInterval: 3)
        see("reopened")
        let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play' OR label BEGINSWITH %@", game)).firstMatch
        let again = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Connect to'")).firstMatch
        if again.exists { again.poke() } else if play.exists, !app.textViews.firstMatch.exists { play.poke() }
        Thread.sleep(forTimeInterval: 12)
        see("playing-again"); note("reopened"); timed("reopened")
        walks(3, "reopened")
        app.keys("lk\n")
        Thread.sleep(forTimeInterval: 15)
        see("last"); note("last")
        XCTFail("the end: read the log")
    }
}

extension XCUIElement {
    @MainActor private var keyboardUp: Bool { keyboards.firstMatch.exists }
    @MainActor fileprivate func showing(in app: XCUIApplication) -> Bool {
        {
            guard exists, !frame.isEmpty else { return false }
            let middle = CGPoint(x: frame.midX, y: frame.midY)
            let keys = app.keyboards.firstMatch
            return app.frame.contains(middle) && !(keys.exists && keys.frame.insetBy(dx: 0, dy: -50).contains(middle))
        }()
    }
    /// Typing that ends no walk
    @MainActor fileprivate func keys(_ text: String) {
        if keyboards.firstMatch.waitForExistence(timeout: 3) { typeText(text) } else { print("WALK evening: no keyboard for \(text.prefix(40))") }
    }
    /// A tap that ends no walk: where the element is, if it is anywhere
    @MainActor fileprivate func poke() {
        for _ in 0..<5 {
            if waitForExistence(timeout: 2), !frame.isEmpty, frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite {
                coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        print("WALK evening: nothing to tap at \(self)")
    }
}
