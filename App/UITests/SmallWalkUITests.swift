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
final class SmallWalkUITests: UITestCase {
    private var app: XCUIApplication!
    private var server: LivingGame!
    private var shot = 0, downs = 0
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
        // The whole screen: on its side app.screenshot() cuts half of it away
        let whole = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        whole.name = String(format: "walk-%@-%02d-%@", prefix, shot, what); whole.lifetime = .keepAlways; add(whole)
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
            // Taller than the screen at the largest text: dragged up inside it until the item shows
            for k in 0..<12 where !button(label).showing(in: app) || button(label).frame.midY > app.frame.height * 0.78 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.3)))
                Thread.sleep(forTimeInterval: 0.8)
                if k % 2 == 0 { see("menu-\(menu)-\(k)") }
                if button("Send").exists && !button(label).exists && k > 8 { break }
            }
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
        if app.keyboards.firstMatch.exists { app.navigationBars.firstMatch.tap() }
        if !field.showing(in: app) || field.frame.midY < 80, !settle(field) { see("missing-field-\(label)"); return }
        field.poke()
        app.keys(text)
        guard field.exists else { see("typed-\(label)"); return }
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

    @MainActor private func openGame() throws {
        // The app has the profile from its start (walkPort)
        for _ in 0..<2 {
            let row = profileRow(app, game)
            _ = row.waitForExistence(timeout: 30)
            Thread.sleep(forTimeInterval: 2)
            // Not scrollEitherWay, whose swipe down from the top brings iOS's notifications over the app
            // Taller than the band at the largest text, and clear of the bar where the list begins
            if !row.showing(in: app) || !(90...350).contains(row.frame.midY) { _ = settle(row) }
            row.poke()
            for _ in 0..<20 where !server.summary.contains("up true") { Thread.sleep(forTimeInterval: 1) }
            if server.summary.contains("up true") { Thread.sleep(forTimeInterval: 5); return }
        }
        see("no-game")
        throw NSError(domain: "the game did not open", code: 1)
    }

    /// What XCTest's own audit says of the screen, every finding, none of them failing
    @MainActor private func look(_ what: String) {
        see(what)
        let screen = app.frame
        if let now = try? app.snapshot() {
            func gather(_ at: any XCUIElementSnapshot, _ scrolls: Bool) {
                let inside = scrolls || [.scrollView, .collectionView, .table].contains(at.elementType)
                if [.button, .switch, .textField, .textView, .staticText, .slider].contains(at.elementType), !at.frame.isEmpty {
                    let f = at.frame
                    if f.minX < screen.minX - 1 || f.maxX > screen.maxX + 1 || (!inside && (f.minY < screen.minY - 1 || f.maxY > screen.maxY + 1)) {
                        print("OUT \(prefix) \(shot) \(what): \(at.elementType.rawValue) '\(at.label.prefix(60))' \(f)")
                    }
                }
                at.children.forEach { gather($0, inside) }
            }
            gather(now, false)
        }
        // Text that moves while the audit looks at it ends the test
        // Each look at the largest text takes long: there what is cut off alone, and never the pages' feet
        guard !what.contains("-down") else { return }
        server.pace(0.0001); Thread.sleep(forTimeInterval: 1)
        defer { server.pace(prefix == "largest" ? 2 : 0.3) }
        do {
            try app.performAccessibilityAudit(for: prefix.hasSuffix("dark") ? [.contrast, .hitRegion, .textClipped] : [.textClipped]) { [prefix, shot] issue in
                let e = issue.element.flatMap { $0.exists ? $0 : nil }
                if let words = e?.label, words.hasPrefix("[") || words.hasPrefix("HP:") { return true }
                print("AUDIT \(prefix) \(shot) \(what): \(issue.compactDescription) | \(e.map { "'\($0.label.prefix(70))' \($0.frame)" } ?? "?") | \(issue.detailedDescription.prefix(160))")
                return true
            }
        } catch { print("AUDIT \(prefix) \(shot) \(what): failed \(error.localizedDescription.prefix(120))") }
        if prefix.hasSuffix("dark") { contrast(what) }
    }

    /// The screen, and what is below it, a swipe at a time until it stays as it was
    @MainActor private func page(_ what: String, most: Int = 7) {
        look(what)
        var last = visible()
        downs = 0
        for k in 1..<max(2, most) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)))
            Thread.sleep(forTimeInterval: 1)
            let now = visible()
            if now == last { break }
            downs += 1
            last = now
            look("\(what)-down\(k)")
        }
    }
    @MainActor private func visible() -> [String] {
        var said: [String] = []
        func gather(_ at: any XCUIElementSnapshot) {
            if !at.label.isEmpty { said.append("\(at.label.prefix(30)) \(Int(at.frame.minY))") }
            at.children.forEach(gather)
        }
        if let now = try? app.snapshot() { gather(now) }
        return said
    }
    @MainActor private func toTop() {
        for _ in 0..<downs { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))) }
        downs = 0; Thread.sleep(forTimeInterval: 1)
    }

    /// Every row of the list on screen that opens a page, opened, looked at to its foot, and left again
    @MainActor private func crawl(_ what: String, but skipped: [String] = [], most: Int = 30) {
        var rows: [String] = []
        for _ in 0..<8 {
            let before = rows.count
            for row in app.collectionViews.buttons.allElementsBoundByIndex.map(\.label) where !rows.contains(row) && !row.isEmpty { rows.append(row) }
            let was = visible()
            app.swipeUp(); downs += 2
            if rows.count == before, visible() == was { break }
        }
        print("WALK \(prefix) rows of \(what): \(rows)")
        toTop()
        let title = app.navigationBars.firstMatch.identifier
        for row in rows.prefix(most) where !skipped.contains(where: { row.hasPrefix($0) }) {
            let it = app.collectionViews.buttons.matching(NSPredicate(format: "label == %@", row)).firstMatch
            for _ in 0..<8 where !it.showing(in: app) { app.swipeUp(); downs += 2 }
            guard it.showing(in: app) else { print("WALK \(prefix) \(what): '\(row.prefix(50))' not found again"); toTop(); continue }
            it.poke()
            Thread.sleep(forTimeInterval: 1.5)
            if app.navigationBars.firstMatch.identifier == title, app.sheets.count == 0 {
                see("\(what)-same-\(row.prefix(18))")
            } else {
                let above = downs
                page("\(what)-\(row.prefix(18))", most: 6)
                leave(); downs = above
            }
            toTop()
        }
    }
    /// Out of the page on top: its Cancel, Close or Done, or the way back
    @MainActor private func leave() {
        for name in ["Cancel", "Close", "Done"] where app.navigationBars.buttons[name].exists { app.navigationBars.buttons[name].firstMatch.poke(); Thread.sleep(forTimeInterval: 1.5); return }
        app.navigationBars.buttons.firstMatch.poke(); Thread.sleep(forTimeInterval: 1.5)
    }
    @MainActor private func menuOf(_ item: String, _ named: String) -> Bool {
        fromGame(item)
        Thread.sleep(forTimeInterval: 2)
        see("opened-\(named)")
        return true
    }

    @MainActor private func halfHour(_ named: String, _ arguments: [String]) throws {
        prefix = named
        continueAfterFailure = true
        server = try LivingGame()
        defer { server.stop() }
        app = XCUIApplication()
        app.launchArguments += arguments + ["-walkFolder", "YES"] + Self.reset
        app.launch()
        Thread.sleep(forTimeInterval: 6)

        // The notifications' question, then the system's
        page("first", most: 2); toTop()
        if button("Continue").exists { button("Continue").poke(); Thread.sleep(forTimeInterval: 3); see("system-asks") }
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if system.alerts.buttons["Allow"].waitForExistence(timeout: 5) { system.alerts.buttons["Allow"].tap() } else { print("WALK \(prefix): iOS did not ask") }
        Thread.sleep(forTimeInterval: 2)

        // A game found
        if prefix != "dark" { page("find", most: 4); toTop() }
        let search = app.searchFields.firstMatch
        if prefix != "dark", search.waitForExistence(timeout: 3) {
            search.poke(); app.keys("Aard"); look("find-search")
            // The row itself connects, to a real game: its details alone
            let found = button("About Aardwolf")
            if found.exists { found.poke(); Thread.sleep(forTimeInterval: 2); page("find-details"); leave() }
            see("find-after")
            for name in ["Cancel", "Close", "close"] where app.buttons[name].exists { app.buttons[name].firstMatch.poke(); break }
        }
        toTop()

        // One made by hand
        see("before-add")
        addAGame(app)
        look("editor")
        for _ in 0..<4 where !app.keyboards.firstMatch.exists { app.textFields["Name"].poke(); Thread.sleep(forTimeInterval: 1) }
        app.keys(game)
        look("editor-typing")
        for (label, text) in [("Address", "127.0.0.1"), ("Port", String(server.port))] {
            let field = app.textFields[label]
            if !field.showing(in: app) { scrollEitherWay(to: field, in: app) }
            field.poke()
            if label == "Port" {
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
                app.keys(String(repeating: XCUIKeyboardKey.delete.rawValue, count: (field.value as? String ?? "").count))
            }
            app.keys(text)
            look("editor-\(label)")
        }
        if prefix != "dark" { page("editor-rest"); toTop() }
        app.navigationBars.buttons["Save"].firstMatch.poke()
        let row = profileRow(app, game)
        _ = row.waitForExistence(timeout: 30)
        page("start", most: 4); toTop()
        // Whether the bars stay grey once a sheet has gone, by its button and by a pull
        for how in ["done", "pulled"] {
            button("Help and about").poke(); Thread.sleep(forTimeInterval: 2)
            if how == "done" { leave() } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            }
            Thread.sleep(forTimeInterval: 3); see("help-\(how)")
        }
        tap(row, "row")
        guard button("Scripts of \(game)").waitForExistence(timeout: 20) || button("Next").exists else {
            see("no-game"); XCTFail("the game did not open"); return
        }
        Thread.sleep(forTimeInterval: 8)

        // The tour
        for k in 1...8 {
            look("tour-\(k)")
            if button("Finish").exists {
                for _ in 0..<6 where !button("Finish").showing(in: app) || button("Finish").frame.maxY > app.frame.maxY - 8 {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
                    Thread.sleep(forTimeInterval: 1)
                }
                button("Finish").poke(); break
            }
            if button("Next").exists {
                for _ in 0..<6 where !button("Next").showing(in: app) || button("Next").frame.maxY > app.frame.maxY - 8 {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
                    Thread.sleep(forTimeInterval: 1); see("tour-\(k)-down")
                }
                button("Next").poke()
            } else { print("WALK \(prefix): no tour at \(k)"); break }
            Thread.sleep(forTimeInterval: 1)
        }
        Thread.sleep(forTimeInterval: 2)
        look("game")
        timed("first")
        look("game-keyboard")
        let input = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        input.poke(); app.keys("say a long line that a player types when there is much to tell everybody in the square"); look("game-long-line"); app.keys("\n")
        for name in ["History", "Complete the word"] where button(name).exists { button(name).poke(); Thread.sleep(forTimeInterval: 1); look("game-\(name)"); if name == "History" { leaveSheet() } }

        // The town, for the map
        lua(#"function town() if table.size(getRooms())>0 then return end local a=addAreaName("Town") for i=1,36 do addRoom(i) setRoomArea(i,a) setRoomName(i,"Room "..i) setRoomCoordinates(i,(i-1)%6,-math.floor((i-1)/6),0) end for i=1,36 do if (i-1)%6<5 then setExit(i,i+1,"e") setExit(i+1,i,"w") end if i<31 then setExit(i,i+6,"s") setExit(i+6,i,"n") end end local w=addAreaName("Wild") addRoom(99) setRoomArea(99,w) setRoomCoordinates(99,0,0,0) updateMap() end town() centerview(15)"#)
        look("game-small-map")

        // The menu's screens
        for (item, named) in [("Search the text", "search"), ("Select text", "select"), ("Game options", "options"), ("Packages of \(game)", "packages")] {
            _ = menuOf(item, named)
            if named == "search" { app.keys("wind"); look("search-typed"); for n in ["Close the search", "Close"] where button(n).exists { button(n).poke(); break } } else { page(named, most: prefix == "dark" ? 2 : 6); leave() }
            Thread.sleep(forTimeInterval: 1)
            see("back-from-\(named)")
        }
        _ = menuOf("Settings", "settings"); page("settings", most: 4); toTop(); crawl("settings", but: ["Close", "Done"], most: 14); leave(); see("back-from-settings")
        if prefix != "dark" { _ = menuOf("Help and about", "about"); page("about", most: 6); toTop(); leave(); see("back-from-about") }

        // The scripts, with the alias the long walk missed
        fromGame("Scripts of \(game)")
        Thread.sleep(forTimeInterval: 2)
        page("scripts", most: 4); toTop()
        for (kind, name, pattern, field, does) in [("Aliases", "Look about", "^lk$", "Perl regex", "look"), ("Triggers", "Rats", "A rat attacks", "Text to match", "kick rat")] {
            let it = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", kind)).firstMatch
            tap(it, kind); look("scripts-\(kind)")
            add(name); look("scripts-\(kind)-new")
            type(pattern, into: field); look("scripts-\(kind)-pattern"); type(does, into: "Command"); look("scripts-\(kind)-command")
            apply(); page("scripts-\(kind)-page", most: 6)
            app.navigationBars.buttons.firstMatch.poke(); Thread.sleep(forTimeInterval: 1.5)
            look("scripts-\(kind)-list")
            app.navigationBars.buttons.firstMatch.poke(); Thread.sleep(forTimeInterval: 1.5)
        }
        for name in ["Variables", "Error"] {
            let it = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            if !it.showing(in: app) { scrollEitherWay(to: it, in: app) }
            if it.exists { it.poke(); Thread.sleep(forTimeInterval: 2); page("scripts-\(name)", most: 3); app.navigationBars.buttons.firstMatch.poke(); Thread.sleep(forTimeInterval: 1.5) }
        }
        toGame()
        let kicks = server.summary, asked = Date()
        input.poke(); app.keys("lk\n"); Thread.sleep(forTimeInterval: 8)
        print("WALK \(prefix) alias: look \(server.got("look", since: asked) != nil), lk itself \(server.got("lk", since: asked) != nil); before \(kicks); after \(server.summary)")

        // The map
        if toMap() {
            look("map")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); Thread.sleep(forTimeInterval: 1.5); look("map-room")
            if button("Close the room").exists { button("Close the room").poke() }
            button("Map file").poke(); Thread.sleep(forTimeInterval: 1); look("map-file-menu"); app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.7)).tap(); Thread.sleep(forTimeInterval: 1)
            button("Edit the map").poke(); Thread.sleep(forTimeInterval: 1); look("map-edit"); button("Edit the map").poke()
            let find = app.textFields["Find a room"]
            if find.exists { find.poke(); app.keys("Room 1"); look("map-find"); app.keys("\n") }
            server.pace(8); Thread.sleep(forTimeInterval: 1)
            var here = "Town", lost = 0, tried = 0
            for k in 0..<8 {
                button("Area: " + here).poke()
                let to = here == "Town" ? "Wild" : "Town"
                guard button(to).waitForExistence(timeout: 5) else { print("WALK \(prefix) areas \(k): no menu"); see("areas-no-menu"); continue }
                if k == 0 { see("map-areas") }
                Thread.sleep(forTimeInterval: 1); tried += 1; button(to).poke()
                if button("Area: " + to).waitForExistence(timeout: 6) { here = to } else { lost += 1; see("areas-lost"); app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.4)).tap() }
                Thread.sleep(forTimeInterval: 1.5)
            }
            print("WALK \(prefix) areas at 8 a second: \(lost) of \(tried) taps lost")
            server.pace(2)
            app.buttons["Map"].firstMatch.poke()
        } else { see("no-map") }

        // A drop, and the start screen with a game open
        server.drop(downFor: 0); Thread.sleep(forTimeInterval: 3); look("dropped")
        let again = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reconnect'")).firstMatch
        if again.exists { again.poke(); Thread.sleep(forTimeInterval: 4) }
        ends("reconnected"); look("reconnected")
        backToList(app); Thread.sleep(forTimeInterval: 2); page("start-open", most: 4)
        note("end")
        XCTFail("the end: read the log")
    }
    @MainActor private func leaveSheet() {
        Thread.sleep(forTimeInterval: 1)
        for name in ["Close", "Cancel", "Done"] where app.navigationBars.buttons[name].exists { app.navigationBars.buttons[name].firstMatch.poke(); Thread.sleep(forTimeInterval: 1); return }
        if app.navigationBars["Command history"].exists { app.navigationBars["Command history"].buttons.firstMatch.poke(); Thread.sleep(forTimeInterval: 1.5) }
    }

    /// The game open at the largest text, text coming, and how long the app takes to answer, for ten minutes
    @MainActor private func answers(_ named: String, tour: Bool, swipes: Bool) throws {
        prefix = named
        continueAfterFailure = true
        server = try LivingGame()
        defer { server.stop() }
        app = XCUIApplication()
        app.launchArguments += Self.largestText + (tour ? [] : Self.noGameTour) + Self.noNotificationsExplanation + ["-ignoreHardwareKeyboard", "YES", "-walkFolder", "YES", "-walkPort", String(server.port)] + Self.reset
        app.launch()
        Thread.sleep(forTimeInterval: 5)
        try openGame()
        see("game"); note("begins")
        for k in 0..<60 {
            if swipes { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: k % 4 < 2 ? 0.62 : 0.35)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: k % 4 < 2 ? 0.22 : 0.75))) }
            Thread.sleep(forTimeInterval: 6)
            let asked = Date()
            let words = (try? app.snapshot()) == nil ? "no answer" : "answered"
            let took = Date().timeIntervalSince(asked)
            if k % 5 == 0 || took > 10 { note("\(words) \(k) after \(String(format: "%.1f", took))") }
            if took > 60 { see("stood-still"); XCTFail("it stood still"); return }
        }
        see("end"); note("ends")
        XCTFail("the end: read the log")
    }
    @MainActor func testAnswersTourSwiped() throws { try answers("tour-swiped", tour: true, swipes: true) }
    @MainActor func testAnswersTourLeft() throws { try answers("tour-left", tour: true, swipes: false) }
    @MainActor func testAnswersTextSwiped() throws { try answers("text-swiped", tour: false, swipes: true) }

    /// A fresh install with the game open and the town made, at each look the text all but still
    @MainActor private func begin(_ named: String, large: Bool, tour: Bool = false, town: Bool = false) throws {
        prefix = named + (large ? "-large" : "-dark")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        server = try LivingGame(); server.pace(0.3)
        app = XCUIApplication()
        app.launchArguments += (large ? Self.largestText : []) + (tour ? [] : Self.noGameTour) + Self.noNotificationsExplanation + Self.noCallouts + ["-ignoreHardwareKeyboard", "YES", "-walkFolder", "YES", "-walkPort", String(server.port)] + Self.reset
        app.launch()
        Thread.sleep(forTimeInterval: 5)
        try openGame()
        see("game")
        guard town else { return }
        lua(#"function town() if table.size(getRooms())>0 then return end local a=addAreaName("Town") for i=1,36 do addRoom(i) setRoomArea(i,a) setRoomName(i,"Room "..i) setRoomCoordinates(i,(i-1)%6,-math.floor((i-1)/6),0) end for i=1,36 do if (i-1)%6<5 then setExit(i,i+1,"e") setExit(i+1,i,"w") end if i<31 then setExit(i,i+6,"s") setExit(i+6,i,"n") end end local w=addAreaName("Wild") addRoom(99) setRoomArea(99,w) setRoomCoordinates(99,0,0,0) updateMap() end town() centerview(15)"#)
        see("town")
        if button("Hide the keyboard").exists { button("Hide the keyboard").poke(); Thread.sleep(forTimeInterval: 1) }
    }
    /// Each text's contrast as drawn: the commonest colour of its frame, and the one furthest from it, as WCAG has it
    @MainActor private func contrast(_ what: String) {
        guard let now = try? app.snapshot(), let picture = XCUIScreen.main.screenshot().image.cgImage else { return }
        let turned = app.frame.width > app.frame.height && picture.width < picture.height
        let scale = CGFloat(turned ? picture.height : picture.width) / app.frame.width, high = app.frame.height
        func light(_ r: Int, _ g: Int, _ b: Int) -> Double {
            func l(_ v: Int) -> Double { let c = Double(v) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * l(r) + 0.7152 * l(g) + 0.0722 * l(b)
        }
        func gather(_ at: any XCUIElementSnapshot) {
            let f = at.frame.intersection(app.frame)
            if [.staticText, .button, .textField].contains(at.elementType), f.width > 4, f.height > 4,
                let crop = picture.cropping(to: turned ? CGRect(x: (high - f.maxY) * scale, y: f.minX * scale, width: f.height * scale, height: f.width * scale) : CGRect(x: f.minX * scale, y: f.minY * scale, width: f.width * scale, height: f.height * scale)) {
                let w = crop.width, h = crop.height
                var bytes = [UInt8](repeating: 0, count: w * h * 4)
                let context = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
                var counts: [Int: Int] = [:], lights: [Double] = []
                for i in stride(from: 0, to: bytes.count, by: 4) {
                    counts[Int(bytes[i]) << 16 | Int(bytes[i + 1]) << 8 | Int(bytes[i + 2]), default: 0] += 1
                    lights.append(light(Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2])))
                }
                guard let most = counts.max(by: { $0.value < $1.value })?.key else { return }
                let ground = light(most >> 16, most >> 8 & 255, most & 255)
                lights.sort()
                let ends = [lights[lights.count / 200], lights[lights.count - 1 - lights.count / 200]]
                let ratio = ends.map { (max($0, ground) + 0.05) / (min($0, ground) + 0.05) }.max() ?? 0
                if ratio < 4.5 {
                    print("CONTRAST \(prefix) \(shot) \(what): \(String(format: "%.1f", ratio)) \(at.elementType.rawValue) '\(at.label.prefix(50))' on \(at.isEnabled) \(at.frame)")
                    let a = XCTAttachment(image: UIImage(cgImage: crop)); a.name = "contrast-\(prefix)-\(shot)-\(Int(f.minX))-\(Int(f.minY))"; a.lifetime = .keepAlways; add(a)
                }
            }
            at.children.forEach(gather)
        }
        gather(now)
    }
    /// The row's top on the screen, from wherever the list is; tapped near its top, as one may be taller than the screen
    @MainActor private func open(_ row: String) -> Bool {
        let it = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
        for way in [true, false] {
            for _ in 0..<45 {
                if it.exists, (70...(app.frame.maxY - 60)).contains(it.frame.minY) {
                    it.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 22)).tap(); Thread.sleep(forTimeInterval: 2); return true
                }
                let from = way ? 0.62 : 0.4, to = way ? 0.42 : 0.6
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
            }
        }
        print("WALK \(prefix): no \(row)"); see("missing-\(row)"); return false
    }
    /// The default size, where the room is short too: the banner, the search and the keyboard, upright and on its side
    @MainActor private func partBanner(_ large: Bool) throws {
        try begin("banner", large: large)
        defer { XCUIDevice.shared.orientation = .portrait }
        let line = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
        look("game")
        line.poke(); app.keys("sa"); look("keyboard")
        server.drop(downFor: 0); Thread.sleep(forTimeInterval: 3); look("dropped")
        XCUIDevice.shared.orientation = .landscapeLeft; Thread.sleep(forTimeInterval: 3); look("dropped-side")
        if !app.keyboards.firstMatch.exists { line.poke(); Thread.sleep(forTimeInterval: 1.5); look("dropped-side-keyboard") }
        fromGame("Search the text"); Thread.sleep(forTimeInterval: 2); app.keys("wind"); look("search-side")
        XCUIDevice.shared.orientation = .portrait; Thread.sleep(forTimeInterval: 3); look("search-dropped")
        button("Close the search").poke(); Thread.sleep(forTimeInterval: 1)
        let again = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reconnect to'")).firstMatch
        if again.exists { again.poke(); Thread.sleep(forTimeInterval: 4) }
        look("reconnected")
        end()
    }
    /// Settings' Map page: its row begins with "Map, ", unlike the game's own Map button
    @MainActor private func partMapPage() throws {
        try begin("mappage", large: true)
        fromGame("Settings"); Thread.sleep(forTimeInterval: 2)
        if open("Map, ") { page("Map", most: 12) }
        end()
    }
    @MainActor private func partPages() throws {
        try begin("pages", large: true)
        fromGame("Settings"); Thread.sleep(forTimeInterval: 2)
        for row in ["Map", "Accessibility", "Input", "Connection", "Sound", "Security", "Logging", "Advanced", "Appearance", "Screen reader", "Notifications"] where open(row) { page(row, most: 6); back() }
        if app.navigationBars.buttons["Close"].exists { app.navigationBars.buttons["Close"].firstMatch.poke(); Thread.sleep(forTimeInterval: 2) }
        fromGame("Help and about"); Thread.sleep(forTimeInterval: 2)
        if open("Show changelog") { page("changelog", most: 3) }
        end()
    }
    @MainActor private func nudge() { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))) }
    /// A fresh install's first screen, the notifications' question with it
    @MainActor private func partFirst(_ large: Bool) throws {
        prefix = "first" + (large ? "-large" : "-dark"); continueAfterFailure = true
        server = try LivingGame(); app = XCUIApplication(); XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments += (large ? Self.largestText : []) + Self.noGameTour + Self.noCallouts + ["-ignoreHardwareKeyboard", "YES", "-walkFolder", "YES", "-walkPort", String(server.port)] + Self.reset
        app.launch(); Thread.sleep(forTimeInterval: 6)
        look("first")
        if !button("Continue").exists { try openGame(); Thread.sleep(forTimeInterval: 3) }
        page("question", most: 8)
        if button("Continue").exists { button("Continue").poke(); Thread.sleep(forTimeInterval: 3); see("system-asks") } else { print("WALK \(prefix): no question") }
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if system.alerts.buttons["Allow"].waitForExistence(timeout: 5) { system.alerts.buttons["Allow"].tap() }
        Thread.sleep(forTimeInterval: 2); look("after")
        end()
    }
    @MainActor private func back() { app.navigationBars.buttons.firstMatch.poke(); Thread.sleep(forTimeInterval: 1.5) }
    @MainActor private func end() { server.stop(); note("end"); XCTFail("the end: read the log") }

    @MainActor private func partGame(_ large: Bool) throws {
        try begin("game", large: large, tour: true)
        for k in 1...6 {
            look("tour-\(k)")
            let on = button("Finish").exists ? "Finish" : "Next"
            guard button(on).exists else { break }
            for d in 0..<6 where !button(on).showing(in: app) || button(on).frame.maxY > app.frame.maxY - 8 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
                Thread.sleep(forTimeInterval: 1); see("tour-\(k)-down\(d)")
            }
            button(on).poke(); Thread.sleep(forTimeInterval: 1.5)
            if on == "Finish" { break }
        }
        look("playing"); timed("first"); look("typed")
        app.keys("say a long line that a player types when there is much to tell everybody in the square"); look("long-line"); app.keys("\n")
        button("History").poke(); Thread.sleep(forTimeInterval: 1.5); look("history"); button("Close the history").poke(); Thread.sleep(forTimeInterval: 1.5)
        app.keys("sa"); button("Complete the word").poke(); Thread.sleep(forTimeInterval: 1); look("completed")
        if button("Hide the keyboard").exists { button("Hide the keyboard").poke() }
        fromGame("Search the text"); Thread.sleep(forTimeInterval: 2); app.keys("wind"); look("search")
        button("Close the search").poke(); Thread.sleep(forTimeInterval: 1)
        fromGame("Select text"); Thread.sleep(forTimeInterval: 2); look("select"); back(); see("after-select")
        server.drop(downFor: 0); Thread.sleep(forTimeInterval: 3); look("dropped")
        end()
    }
    @MainActor private func partMenu(_ large: Bool) throws {
        try begin("menu", large: large)
        fromGame("Game options"); Thread.sleep(forTimeInterval: 2); page("options", most: 12); toTop(); app.navigationBars.buttons["Done"].firstMatch.poke(); Thread.sleep(forTimeInterval: 2)
        see("after-options")
        fromGame("Packages of \(game)"); Thread.sleep(forTimeInterval: 3); page("packages", most: 6); toTop()
        for tab in ["Explore", "Installed"] where app.buttons[tab].exists { app.buttons[tab].firstMatch.poke(); Thread.sleep(forTimeInterval: 4); look("packages-\(tab)") }
        let one = app.collectionViews.buttons.element(boundBy: 0)
        if one.exists { one.poke(); Thread.sleep(forTimeInterval: 2); page("package", most: 10); back() }
        app.navigationBars.buttons["Done"].firstMatch.poke(); Thread.sleep(forTimeInterval: 2)
        try helpPages()
        end()
    }
    @MainActor private func partHelp(_ large: Bool) throws { try begin("help", large: large); try helpPages(); end() }
    @MainActor private func helpPages() throws {
        fromGame("Help and about"); Thread.sleep(forTimeInterval: 2); look("help")
        for row in ["Report a problem", "Show changelog"] {
            let it = button(row)
            guard settle(it) else { see("missing-\(row)"); continue }
            it.poke(); Thread.sleep(forTimeInterval: 3); page("help-\(row)", most: 10); back()
        }
    }
    @MainActor private func partSettings(_ large: Bool) throws {
        try begin("settings", large: large)
        fromGame("Settings"); Thread.sleep(forTimeInterval: 2); page("list", most: 16); toTop()
        for row in large ? ["Screen reader", "Notifications"] : ["Display & text", "Colours", "Map", "Accessibility", "Input", "Connection", "Sound", "Security", "Logging", "Advanced", "Appearance", "Screen reader", "Notifications"] {
            let it = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            for _ in 0..<12 where !it.exists || it.frame.midY < 100 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))); if it.exists, it.frame.midY > 100 { break } }
            for _ in 0..<14 where !it.exists { nudge() }
            guard settle(it) else { print("WALK \(prefix): no \(row)"); see("missing-\(row)"); continue }
            it.poke(); Thread.sleep(forTimeInterval: 1.5)
            guard !app.navigationBars["Settings"].exists else { see("not-opened-\(row)"); continue }
            page(row, most: large ? 9 : 7); back()
        }
        end()
    }
    @MainActor private func partScripts(_ large: Bool) throws {
        try begin("scripts", large: large)
        fromGame("Scripts of \(game)"); Thread.sleep(forTimeInterval: 2)
        page("library", most: 10); toTop()
        for (kind, name, pattern, field, does) in [("Aliases", "Look about", "^lk$", "Perl regex", "look"), ("Triggers", "Rats", "A rat attacks", "Text to match", "kick rat")] {
            let kindRow = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", kind)).firstMatch
            guard settle(kindRow) else { see("missing-\(kind)"); continue }
            kindRow.poke(); Thread.sleep(forTimeInterval: 1.5); look(kind)
            add(name); look("\(kind)-new")
            type(pattern, into: field); look("\(kind)-pattern"); type(does, into: "Command"); look("\(kind)-command")
            apply(); page("\(kind)-page", most: 14); toTop()
            back(); look("\(kind)-list"); back()
        }
        for name in ["Variables", "Error"] {
            let it = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            guard settle(it) else { print("WALK \(prefix): no \(name)"); see("missing-\(name)"); continue }
            it.poke(); Thread.sleep(forTimeInterval: 2); page(name, most: 6); back()
        }
        if app.navigationBars.buttons["Done"].exists { app.navigationBars.buttons["Done"].firstMatch.poke() }
        Thread.sleep(forTimeInterval: 2); see("to-type-the-alias")
        let before = server.summary, asked = Date()
        let input = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
        input.poke(); app.keys("lk\n"); server.pace(4); Thread.sleep(forTimeInterval: 12)
        print("WALK \(prefix) alias: look \(server.got("look", since: asked) != nil), lk itself \(server.got("lk", since: asked) != nil); before \(before); after \(server.summary)")
        see("played")
        end()
    }
    @MainActor private func partMap(_ large: Bool) throws {
        try begin("map", large: large, town: true)
        look("small-map")
        button("Show the map's controls").poke(); Thread.sleep(forTimeInterval: 1); look("small-map-controls"); button("Hide the map's controls").poke()
        guard toMap() else { see("no-map"); end(); return }
        look("map")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.52)).tap(); Thread.sleep(forTimeInterval: 1.5); look("room")
        if button("Close the room").exists { button("Close the room").poke() }
        button("Map file").poke(); Thread.sleep(forTimeInterval: 1.5); see("file-menu"); app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.97)).tap(); Thread.sleep(forTimeInterval: 1)
        button("Edit the map").poke(); Thread.sleep(forTimeInterval: 1); look("edit"); button("Edit the map").poke()
        let find = app.textFields["Find a room"]
        find.poke(); app.keys("Room 1"); Thread.sleep(forTimeInterval: 1); look("find"); app.keys("\n"); Thread.sleep(forTimeInterval: 1.5); look("found")
        for name in ["Close the rooms found", "Close the room", "Clear"] where button(name).exists { button(name).poke(); Thread.sleep(forTimeInterval: 1); see("map-after-\(name)") }
        if button("Hide the keyboard").exists { button("Hide the keyboard").poke() }
        server.pace(8)
        var here = "Town", lost = 0, tried = 0
        for k in 0..<8 {
            button("Area: " + here).poke()
            let to = here == "Town" ? "Wild" : "Town"
            guard button(to).waitForExistence(timeout: 5) else { print("WALK \(prefix) areas \(k): no menu"); see("areas-no-menu"); continue }
            if k == 0 { see("areas") }
            Thread.sleep(forTimeInterval: 1); tried += 1; button(to).poke()
            if button("Area: " + to).waitForExistence(timeout: 6) { here = to } else { lost += 1; see("areas-lost"); app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.4)).tap() }
            Thread.sleep(forTimeInterval: 1.5)
        }
        print("WALK \(prefix) areas at 8 a second: \(lost) of \(tried) taps lost")
        end()
    }
    /// Into the band of the screen that no bar and no search field covers, and still there
    @MainActor private func settle(_ it: XCUIElement) -> Bool {
        var gone = 0
        for _ in 0..<40 {
            guard it.exists, !it.frame.isEmpty else {
                // Past it, on a page that makes its rows as they come
                gone += 1
                if gone % 16 < 8 { nudge() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))) }
                Thread.sleep(forTimeInterval: 0.8); continue
            }
            let y = it.frame.midY
            if (100...260).contains(y) { Thread.sleep(forTimeInterval: 0.6); if it.exists, abs(it.frame.midY - y) < 1 { return true }; continue }
            let far = min(110, max(45, abs(y - 180))) / app.frame.height
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 + (y > 260 ? -far : far))))
            Thread.sleep(forTimeInterval: 0.8)
        }
        print("WALK \(prefix): never settled: \(it)"); return false
    }
    /// A tap where the element is in sight alone, and a word where it is not
    @MainActor @discardableResult private func press(_ element: XCUIElement, _ what: String) -> Bool {
        guard element.waitForExistence(timeout: 4), element.showing(in: app), element.frame.midY > 76 || element.frame.midY < 60 else { print("WALK \(prefix): not in sight: \(what)"); see("missing-\(what)"); return false }
        element.poke(); Thread.sleep(forTimeInterval: 1.5); return true
    }
    @MainActor private func bringUp(_ element: XCUIElement) {
        for _ in 0..<6 where element.exists && element.frame.midY < 80 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))); Thread.sleep(forTimeInterval: 0.6) }
        for _ in 0..<30 where !element.showing(in: app) || element.frame.midY > app.frame.maxY - 40 { nudge() }
    }
    @MainActor private func hideKeys() {
        if button("Hide the keyboard").exists { button("Hide the keyboard").poke(); Thread.sleep(forTimeInterval: 1.5) }
    }
    @MainActor private func awayFromMenu() { app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.97)).tap(); Thread.sleep(forTimeInterval: 1) }

    /// The start screen, Mudlet's games, a game added and one changed. The listed games lead to this Mac alone (walkPort)
    @MainActor private func partStart(_ large: Bool) throws {
        prefix = "start" + (large ? "-large" : "-dark"); continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        server = try LivingGame(); server.pace(0.3); app = XCUIApplication()
        app.launchArguments += (large ? Self.largestText : []) + Self.noGameTour + Self.noNotificationsExplanation + Self.noCallouts + ["-ignoreHardwareKeyboard", "YES", "-walkFolder", "YES", "-walkPort", String(server.port)] + Self.reset
        app.launch(); Thread.sleep(forTimeInterval: 8)
        page("home", most: 6); toTop()
        let row = profileRow(app, game)
        if row.showing(in: app) { row.press(forDuration: 1.3); Thread.sleep(forTimeInterval: 1); see("row-menu"); awayFromMenu() }
        let find = start("Find a game"); bringUp(find)
        if press(find, "find") {
            page("find", most: 4); toTop()
            if !app.searchFields.firstMatch.exists, button("Search").exists { button("Search").poke(); Thread.sleep(forTimeInterval: 1) }
            let field = app.searchFields.firstMatch
            if field.waitForExistence(timeout: 3) {
                field.poke(); app.keys("Aard"); Thread.sleep(forTimeInterval: 1); look("find-typed"); app.keys("\n"); Thread.sleep(forTimeInterval: 1); look("find-searched")
                let about = button("About Aardwolf")
                if press(about, "about-a-game") { page("game-details", most: 8); toTop(); leave() }
            } else { see("no-search") }
            see("after-find")
            for name in ["Cancel", "Close", "close"] where app.buttons[name].exists { app.buttons[name].firstMatch.poke(); Thread.sleep(forTimeInterval: 1); break }
            if button("Back").exists { button("Back").poke() } else if app.navigationBars.buttons.firstMatch.exists { back() }
            Thread.sleep(forTimeInterval: 1); see("home-again")
        }
        toTop()
        let add = start("Add a game"); bringUp(add)
        if press(add, "add-a-game") {
            page("editor", most: 10); toTop()
            for (label, text) in [("Name", "Harbour"), ("Address", "127.0.0.1"), ("Port", "4000")] {
                let field = app.textFields[label]; bringUp(field)
                if press(field, label) { app.keys(text); look("editor-\(label)") }
                if app.keyboards.firstMatch.exists, app.keyboards.buttons["Done"].exists { app.keyboards.buttons["Done"].tap(); Thread.sleep(forTimeInterval: 1) }
            }
            press(app.navigationBars.buttons["Cancel"].firstMatch, "cancel"); see("editor-discard")
            if button("Discard Changes").exists { button("Discard Changes").poke(); Thread.sleep(forTimeInterval: 1.5) }
        }
        toTop()
        let edit = start("Edit \(game)"); bringUp(edit)
        if press(edit, "edit-a-game") { page("edit", most: 12); leave() }
        see("end-of-start")
        end()
    }

    /// The game screen in play: scrolled back, a line's menu, lines selected, the history's pins, a script's windows
    @MainActor private func partPlay(_ large: Bool) throws {
        try begin("play", large: large)
        hideKeys(); server.pace(4); Thread.sleep(forTimeInterval: 12); see("coming"); server.pace(0.3)
        for _ in 0..<3 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.35)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.65))) }
        Thread.sleep(forTimeInterval: 1); look("scrolled-back")
        server.pace(4); Thread.sleep(forTimeInterval: 5); see("scrolled-back-text-coming"); server.pace(0.3)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45)).press(forDuration: 1.4); Thread.sleep(forTimeInterval: 1.5); see("line-menu")
        let make = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'trigger'")).firstMatch
        for _ in 0..<4 where make.exists && make.frame.midY > app.frame.maxY - 40 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.4))); Thread.sleep(forTimeInterval: 1) }
        if make.exists { make.poke(); Thread.sleep(forTimeInterval: 2) }
        if app.navigationBars["Make a Trigger"].exists { page("make-a-trigger", most: 8); toTop(); leave(); see("after-make-a-trigger"); if app.navigationBars.buttons["Done"].exists { app.navigationBars.buttons["Done"].firstMatch.poke(); Thread.sleep(forTimeInterval: 2) } } else { awayFromMenu() }
        let jump = start("Jump to newest"); if jump.exists { jump.poke(); Thread.sleep(forTimeInterval: 1.5) }
        see("newest")
        press(button("Game"), "game-menu"); look("game-menu"); awayFromMenu()
        fromGame("Select text"); Thread.sleep(forTimeInterval: 2)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.45)).tap(); Thread.sleep(forTimeInterval: 1); look("select-one")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.65)).tap(); Thread.sleep(forTimeInterval: 1); look("select-more")
        leave(); see("after-select")
        send("look"); send("kick rat"); hideKeys()
        if press(button("History"), "history") {
            look("history"); app.keys("\n"); Thread.sleep(forTimeInterval: 1.5); see("history-keyboard-down")
            let sent = app.collectionViews.buttons.matching(NSPredicate(format: "label == 'kick rat'")).firstMatch
            if settle(sent) { sent.press(forDuration: 1.3); Thread.sleep(forTimeInterval: 1); see("history-menu") }
            press(start("Pin "), "pin"); look("history-pinned"); press(button("Close the history"), "close-history")
        }
        hideKeys(); look("pinned"); app.textFields.firstMatch.exists ? app.textFields.firstMatch.poke() : app.textViews.firstMatch.poke()
        Thread.sleep(forTimeInterval: 1.5); look("pinned-keyboard")
        lua(#"createGauge("hp",200,20,10,10,"HP 60","red") setGauge("hp",60,100,"HP 60") setBorderTop(45)"#); hideKeys(); look("gauge")
        lua(#"createLabel("lab",230,5,120,32,1) setBackgroundColor("lab",40,60,120,255) echo("lab","A label") createMiniConsole("mini",360,0,200,40) echo("mini","A small console\nof two lines\n")"#); hideKeys(); look("label")
        lua(#"tempButtonToolbar("Bar",0,0) tempButton("Bar","look",0) tempButton("Bar","kick rat",0)"#); hideKeys(); look("buttons")
        lua(#"openUserWindow("Chat") echo("Chat","Bob: hello there, are you about?\nAnn: here\n")"#); hideKeys(); look("window")
        app.textFields.firstMatch.exists ? app.textFields.firstMatch.poke() : app.textViews.firstMatch.poke()
        Thread.sleep(forTimeInterval: 1.5); look("window-keyboard"); hideKeys()
        if press(button("Map"), "map") { look("window-and-map") }
        end()
    }

    /// Two games open, and the list of them
    @MainActor private func partGames(_ large: Bool) throws {
        prefix = "games" + (large ? "-large" : "-dark"); continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        server = try LivingGame(); server.pace(0.3); app = XCUIApplication()
        let second = try LivingGame(); second.pace(0.3); defer { second.stop() }
        app.launchArguments += (large ? Self.largestText : []) + Self.noGameTour + Self.noNotificationsExplanation + ["-ignoreHardwareKeyboard", "YES", "-walkFolder", "YES", "-walkPort", String(server.port), "-walkPort2", String(second.port)] + Self.reset
        XCUIDevice.shared.press(.home); Thread.sleep(forTimeInterval: 2)
        app.launch(); Thread.sleep(forTimeInterval: 5); see("launched")
        try openGame()
        if app.navigationBars.buttons.firstMatch.exists { back() }
        Thread.sleep(forTimeInterval: 1); page("start-one-open", most: 6); toTop()
        let row = profileRow(app, "Morning"); bringUp(row); press(row, "morning"); Thread.sleep(forTimeInterval: 6)
        look("callout")
        let title = start("Morning, "); press(title, "title"); Thread.sleep(forTimeInterval: 1); page("open-games", most: 6)
        let shut = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close Evening'")).firstMatch
        toTop(); bringUp(shut); if press(shut, "close-a-game") { look("close-question"); if button("Cancel").exists { button("Cancel").poke() } else { awayFromMenu() } }
        see("end-of-games")
        end()
    }

    /// Whether XCTest's appearance reaches the app: the simulator is dark at first, by simctl
    @MainActor func testAppearanceProbe() throws {
        continueAfterFailure = true
        let device = XCUIDevice.shared
        device.orientation = .portrait
        func shown(_ what: String, _ change: () -> Void) {
            let before = device.appearance.rawValue
            change()
            let after = device.appearance.rawValue
            app = XCUIApplication()
            app.launchArguments = ["-uiTestScreen", "colourDialog"] + Self.noGameTour + Self.noCallouts + Self.reset
            app.launch(); Thread.sleep(forTimeInterval: 4)
            print("APPEARANCE \(what): before \(before), after setting \(after), with the app up \(device.appearance.rawValue), centre of the page light \(corner())")
            screenshot(app, named: "appearance-\(what)")
        }
        shown("untouched") {}
        shown("light") { device.appearance = .light }
        shown("dark") { device.appearance = .dark }
        shown("dark-again-waited") { device.appearance = .dark; Thread.sleep(forTimeInterval: 5) }
        shown("light-again") { device.appearance = .light }
        shown("light-then-dark") { device.appearance = .light; device.appearance = .dark }
        device.appearance = .light; device.appearance = .dark; Thread.sleep(forTimeInterval: 4)
        print("APPEARANCE set with the app up: \(device.appearance.rawValue), light \(corner())"); screenshot(app, named: "appearance-app-up")
    }
    /// How light the sheet's edge is, of 255
    @MainActor private func corner() -> Int {
        guard let all = app.screenshot().image.cgImage, let one = all.cropping(to: CGRect(x: 8, y: all.height * 3 / 4, width: 1, height: 1)) else { return -1 }
        var byte = [UInt8](repeating: 0, count: 4)
        CGContext(data: &byte, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Int(byte[0])
    }
    @MainActor func testPartHelpDark() throws { try partHelp(false) }
    @MainActor func testPartStartDark() throws { try partStart(false) }
    @MainActor func testPartStartLarge() throws { try partStart(true) }
    @MainActor func testPartPlayDark() throws { try partPlay(false) }
    @MainActor func testPartPlayLarge() throws { try partPlay(true) }
    @MainActor func testPartGamesDark() throws { try partGames(false) }
    @MainActor func testPartGamesLarge() throws { try partGames(true) }
    @MainActor func testPartGameDark() throws { try partGame(false) }
    @MainActor func testPartGameLarge() throws { try partGame(true) }
    @MainActor func testPartBannerDark() throws { try partBanner(false) }
    @MainActor func testPartBannerLarge() throws { try partBanner(true) }
    @MainActor func testPartMapPageLarge() throws { try partMapPage() }
    @MainActor func testPartPagesLarge() throws { try partPages() }
    @MainActor func testPartFirstDark() throws { try partFirst(false) }
    @MainActor func testPartFirstLarge() throws { try partFirst(true) }
    @MainActor func testPartMapDark() throws { try partMap(false) }
    @MainActor func testPartMapLarge() throws { try partMap(true) }
    @MainActor func testPartMenuDark() throws { try partMenu(false) }
    @MainActor func testPartMenuLarge() throws { try partMenu(true) }
    @MainActor func testPartScriptsDark() throws { try partScripts(false) }
    @MainActor func testPartScriptsLarge() throws { try partScripts(true) }
    @MainActor func testPartSettingsDark() throws { try partSettings(false) }
    @MainActor func testPartSettingsLarge() throws { try partSettings(true) }

    @MainActor func testInTheDark() throws {
        try halfHour("dark", [])
    }
    @MainActor func testAtTheLargestText() throws { try halfHour("largest", Self.largestText) }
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
        // What iOS says of its keyboard on a new device
        if keyboards.firstMatch.waitForExistence(timeout: 3), keyboards.buttons["Continue"].exists { keyboards.buttons["Continue"].tap(); Thread.sleep(forTimeInterval: 1) }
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
