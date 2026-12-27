import XCTest

/// A probe, never for main: plays the game of App/Scripts/walk-mud.py as a player would, a screenshot at each step
final class WalkUITests: FirstUseUITests {
    static let town = "Old Town"
    static var env: [String: String] { ProcessInfo.processInfo.environment }

    override func setUpWithError() throws {
        continueAfterFailure = true
        executionTimeAllowance = 2700
    }

    override func tearDown() async throws {
        await MainActor.run {
            XCUIDevice.shared.orientation = .portrait
            XCUIDevice.shared.appearance = .light
        }
    }

    // MARK: The control port and the app's log

    @discardableResult
    func control(_ path: String) -> String {
        let port = UInt16(Self.env["WALK_CONTROL_PORT"] ?? "") ?? 0
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connected == 0 else {
            print("walk: no control port: \(errno)")
            return ""
        }
        let request = Array("GET \(path) HTTP/1.0\r\n\r\n".utf8)
        _ = write(fd, request, request.count)
        var answer: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 65536)
        while case let got = read(fd, &buffer, buffer.count), got > 0 { answer += buffer[..<got] }
        return String(decoding: answer, as: UTF8.self)
    }

    func appLog() -> String { (try? String(contentsOfFile: Self.env["WALK_LOG"] ?? "", encoding: .utf8)) ?? "" }

    func mark(_ text: String) {
        control("/mark?name=" + text.replacingOccurrences(of: " ", with: "-"))
        print("walk mark: \(text)")
    }

    @MainActor
    func waitForLog(_ text: String, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if appLog().contains(text) { return true }
            usleep(200_000)
        }
        note("Not in the app's log after \(timeout) s: \(text)")
        return false
    }

    // MARK: Steps

    @MainActor
    func start(_ arguments: [String] = [], fresh: Bool = false, frames: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments +=
            ["-ignoreHardwareKeyboard", "YES", "-walkProbe", Self.env["WALK_LOG"] ?? ""]
            + (frames ? ["-walkFrames", "YES"] : []) + arguments
            + (fresh ? [] : Self.noNotificationsExplanation + Self.noGameTour + Self.noCallouts) + Self.reset
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 60), "the app did not start")
        return app
    }

    /// Fills in a new game's page; the character and password where given
    @MainActor
    func addTown(_ app: XCUIApplication, character: String? = nil, password: String? = nil, shots: Bool = false) {
        addAGame(app)
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        if shots { shot(app, "add-a-game-empty") }
        name.tap()
        name.typeText(Self.town)
        if shots { shot(app, "add-a-game-typing") }
        let port = app.textFields["Port"]
        port.tap()
        port.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        let shown = port.value as? String ?? ""
        port.typeText(
            String(repeating: XCUIKeyboardKey.delete.rawValue, count: shown.count)
                + (Self.env["WALK_GAME_PORT"] ?? "4000"))
        app.textFields["Address"].tap()
        app.textFields["Address"].typeText("127.0.0.1")
        if let character, let password {
            let field = app.textFields["Character"]
            scrollTo(field, in: app)
            field.tap()
            field.typeText(character)
            let secret = app.secureTextFields["Password"]
            secret.tap()
            secret.typeText(password)
        }
        if shots { shot(app, "add-a-game-filled") }
        app.buttons["Save"].tap()
        if password != nil { declineSavingThePassword(app) }
        XCTAssertTrue(profileRow(app, Self.town).waitForExistence(timeout: 10), "the game is not on the start screen")
    }

    @MainActor
    func open(_ app: XCUIApplication) {
        profileRow(app, Self.town).tap()
        XCTAssertTrue(app.navigationBars[Self.town].waitForExistence(timeout: 60), "the game screen did not open")
    }

    @MainActor
    func hideKeyboard(_ app: XCUIApplication) {
        let hide = app.buttons["Hide the keyboard"]
        if hide.exists { hide.tap() } else { note("No Hide the keyboard button") }
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 5)
    }

    @MainActor
    func console(_ app: XCUIApplication) -> XCUIElement {
        app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
    }

    /// Back in the app with nothing asked for, as a player would find it
    @MainActor
    func away(_ app: XCUIApplication, seconds: UInt32, other: String? = nil) {
        if let other {
            XCUIApplication(bundleIdentifier: other).activate()
        } else {
            XCUIDevice.shared.press(.home)
        }
        sleep(seconds)
    }

    // MARK: 1. The first ten minutes

    @MainActor
    func firstTenMinutes(_ arguments: [String]) {
        let app = start(arguments, fresh: true)
        let explanation = app.alerts["Allow notifications?"]
        if explanation.waitForExistence(timeout: 20) {
            shot(app, "notifications-explained")
            explanation.buttons["Continue"].tap()
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            if springboard.buttons["Allow"].waitForExistence(timeout: 8) {
                shot(springboard, "notifications-ios-asks")
                springboard.buttons["Allow"].tap()
            }
        } else {
            note("No notifications explanation on the first start")
        }
        XCTAssertTrue(app.navigationBars["Find a game"].waitForExistence(timeout: 30))
        shot(app, "start-screen")
        app.swipeUp()
        shot(app, "start-screen-scrolled")
        app.swipeDown()
        app.swipeDown()
        let find = app.searchFields.firstMatch
        if find.waitForExistence(timeout: 3) {
            find.tap()
            find.typeText("wolf")
            sleep(1)
            shot(app, "start-screen-search")
            for name in ["Close", "Cancel", "close"] where app.buttons[name].exists {
                app.buttons[name].firstMatch.tap()
                break
            }
        } else {
            note("No search field on the start screen")
        }
        _ = listedGame(app, Self.listedGame)
        let about = app.buttons["About \(Self.listedGame)"]
        if about.exists {
            about.tap()
            _ = app.buttons["Connect"].waitForExistence(timeout: 5)
            shot(app, "listed-game-detail")
            for name in ["Close", "Done"] where app.buttons[name].exists {
                app.buttons[name].firstMatch.tap()
                break
            }
            if app.buttons["Connect"].exists { app.navigationBars.buttons.element(boundBy: 0).tap() }
        }
        // Back to the top, where the start screen has Add a game
        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add a game'")).firstMatch
        for _ in 0..<40 where !(add.exists && add.isHittable) { app.swipeDown(velocity: .fast) }
        addTown(app, shots: true)
        shot(app, "my-games")
        open(app)
        takeTheTour(app)
        XCTAssertTrue(waitForText(app, ["by what name"], timeout: 30), "no text from the game")
        shot(app, "connected")
        send(app, Self.character)
        sleep(2)
        shot(app, "new-character")
        send(app, "y")
        sleep(3)
        shot(app, "password-asked")
        send(app, Self.password)
        sleep(2)
        send(app, Self.password)
        for wait in [1, 3, 8] as [UInt32] {
            sleep(wait)
            shot(app, "in-the-world-\(wait)")
        }
        declineSavingThePassword(app)
        send(app, "look")
        sleep(2)
        shot(app, "look")
        let input = app.textFields["Command"]
        input.tap()
        input.typeText("say Hello there, how do I")
        sleep(1)
        shot(app, "typing")
        input.typeText(" get to the market?\n")
        sleep(2)
        shot(app, "said")
        send(app, "score")
        sleep(1)
        shot(app, "score-table")
        send(app, "news")
        sleep(1)
        shot(app, "news-links")

        app.navigationBars.buttons["Map"].tap()
        sleep(3)
        shot(app, "map")
        app.navigationBars.buttons["Map"].tap()
        sleep(1)
        shot(app, "map-put-away")
        if app.keyboards.firstMatch.exists { hideKeyboard(app) }
        sleep(1)
        shot(app, "keyboard-hidden")
        app.buttons["Game"].tap()
        sleep(1)
        shot(app, "game-menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        sleep(1)
        walkWithThePad(app)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        shot(app, "sideways")
        app.textFields["Command"].tap()
        sleep(2)
        shot(app, "sideways-typing")
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        shot(app, "upright-again")

        away(app, seconds: 5)
        app.activate()
        sleep(2)
        shot(app, "back-from-home")
        backToList(app)
        sleep(1)
        shot(app, "my-games-while-connected")
        relaunchKeepingState(app)
        sleep(8)
        shot(app, "started-again")
        if !app.navigationBars[Self.town].exists { open(app) }
        sleep(5)
        shot(app, "started-again-on-the-game")
        send(app, Self.character)
        sleep(2)
        send(app, Self.password)
        sleep(4)
        shot(app, "signed-in-again")
    }

    @MainActor
    func testTenMinutesLight() {
        walk = "light"
        firstTenMinutes([])
    }

    @MainActor
    func testTenMinutesDark() {
        walk = "dark"
        control("/appearance?to=dark")
        firstTenMinutes([])
        control("/appearance?to=light")
    }

    /// Which way of asking for a dark appearance the app hears
    @MainActor
    func testWaysToDark() {
        walk = "ways"
        func look(_ way: String, _ arguments: [String] = []) {
            let app = start(arguments)
            sleep(2)
            shot(app, way)
            print("DARK \(way): simctl says \(control("/appearance").suffix(8)), brightness \(brightness(app))")
        }
        look("nothing")
        XCUIDevice.shared.appearance = .dark
        look("xcuidevice")
        print("DARK read back: \(XCUIDevice.shared.appearance.rawValue)")
        XCUIDevice.shared.appearance = .light
        look("applestyle", ["-AppleInterfaceStyle", "Dark"])
        look("uistyle", ["-UIUserInterfaceStyle", "Dark"])
        control("/appearance?to=dark")
        look("simctl")
        XCUIDevice.shared.appearance = .dark
        look("simctl-and-xcuidevice")
        XCUIDevice.shared.appearance = .light
        control("/appearance?to=light")
        look("light-again")
    }

    @MainActor
    func brightness(_ app: XCUIApplication) -> Double {
        guard let image = app.screenshot().image.cgImage else { return -1 }
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .medium
        context?.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Double(Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2])) / 765
    }

    @MainActor
    func testTenMinutesLargest() {
        walk = "largest"
        firstTenMinutes(Self.largestText)
    }

    // MARK: 2. An evening

    @MainActor
    func burst(_ app: XCUIApplication, _ lines: Int, _ name: String) {
        send(app, "burst \(lines) \(name)")
        _ = waitForLog("shown BURST \(name) DONE", timeout: 120)
        sleep(3)
    }

    @MainActor
    func testEvening() {
        walk = "evening"
        control("/user?name=Annika&password=lantern")
        let app = start(frames: true)
        addTown(app, character: "Annika", password: "lantern")
        open(app)
        XCTAssertTrue(waitForText(app, ["town guard"], timeout: 60), "not logged in by the profile")
        sleep(15)
        shot(app, "signed-in-by-the-profile")

        mark("fight begins")
        send(app, "fight 60 30")
        sleep(5)
        control("/sample?name=fight&s=8")
        sleep(12)
        shot(app, "fight")
        sleep(46)
        shot(app, "fight-over")
        mark("fight ended")

        mark("bursts")
        burst(app, 200, "two")
        burst(app, 1000, "ten")
        control("/sample?name=burst&s=6")
        burst(app, 5000, "fifty")
        burst(app, 5000, "full")
        shot(app, "after-bursts")
        mark("full scrollback fight")
        send(app, "fight 40 30")
        sleep(4)
        control("/sample?name=fight-full&s=8")
        sleep(38)

        mark("typing while a fight goes on")
        send(app, "fight 40 30")
        let input = app.textFields["Command"]
        input.tap()
        let from = Date()
        input.typeText("say this is a line typed while the fight is going on around me")
        print("walk: typed 62 letters in \(Date().timeIntervalSince(from)) s")
        shot(app, "typing-in-a-fight")
        input.typeText("\n")
        sleep(35)

        mark("scrolling in a fight")
        hideKeyboard(app)
        send(app, "fight 60 20")
        sleep(1)
        hideKeyboard(app)
        let text = console(app)
        for _ in 0..<5 { text.swipeDown(velocity: .fast) }
        sleep(1)
        shot(app, "scrolled-back-in-a-fight")
        let before = consoleLines(app)
        sleep(8)
        let after = consoleLines(app)
        note("scrolled back: \(before == after ? "the text stood still" : "the text moved") for 8 s of fight")
        shot(app, "scrolled-back-in-a-fight-later")
        for _ in 0..<5 { text.swipeUp(velocity: .fast) }
        shot(app, "scrolled-on")
        let jump = jumpToNewest(app)
        if jump.exists { jump.tap() }
        sleep(1)
        shot(app, "jumped")
        sleep(40)

        mark("scrolling a full scrollback")
        for _ in 0..<12 { text.swipeDown(velocity: .fast) }
        shot(app, "far-back")
        if jump.exists { jump.tap() }
        sleep(1)
        shot(app, "back-from-far")

        mark("history")
        app.buttons["History"].tap()
        sleep(1)
        shot(app, "history")
        app.buttons["Close the history"].firstMatch.tap()
        send(app, "news")
        sleep(2)
        shot(app, "news")

        mark("search")
        app.buttons["Game"].tap()
        app.buttons["Search the text"].tap()
        let field = app.textFields["Search the game's text"]
        if field.waitForExistence(timeout: 10) {
            field.typeText("mules")
            sleep(2)
            shot(app, "search-typed")
            field.typeText("\n")
            sleep(2)
            shot(app, "search-found")
            for _ in 0..<3 { app.buttons["Find older"].tap() }
            shot(app, "search-older")
            app.buttons["Close the search"].tap()
        }
        sleep(1)
        shot(app, "search-closed")
        if jump.exists { jump.tap() }

        mark("links")
        hideKeyboard(app)
        send(app, "news")
        sleep(2)
        hideKeyboard(app)
        let line = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'warm bread'")).allElementsBoundByIndex
            .last
        if let line {
            line.press(forDuration: 1.2)
            sleep(1)
            shot(app, "line-menu")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            sleep(1)
        }
        shot(app, "line-menu-closed")
        app.buttons["Game"].tap()
        app.buttons["Select text"].tap()
        sleep(3)
        shot(app, "select-text")
        if app.navigationBars.buttons["Done"].exists { app.navigationBars.buttons["Done"].tap() }

        mark("speedwalk")
        send(app, "n;;n;;e;;e;;s;;w;;s;;w")
        sleep(3)
        shot(app, "speedwalk")
        print("walk: told", control("/told"))
        hideKeyboard(app)
        app.navigationBars.buttons["Map"].tap()
        sleep(2)
        shot(app, "map-in-the-evening")
        send(app, "e")
        sleep(2)
        shot(app, "map-walked")
        app.navigationBars.buttons["Map"].tap()

        mark("memory at the end")
        sleep(5)
        mark("over")
    }

    /// With no display link of the probe's own, which would keep the app awake
    @MainActor
    func testIdle() {
        walk = "idle"
        control("/user?name=Annika&password=lantern")
        let app = start()
        mark("start screen idle")
        sleep(15)
        addTown(app, character: "Annika", password: "lantern")
        open(app)
        XCTAssertTrue(waitForText(app, ["town guard"], timeout: 60), "not logged in by the profile")
        sleep(12)
        mark("game idle")
        sleep(5)
        control("/sample?name=idle&s=10")
        sleep(20)
        app.textFields["Command"].tap()
        sleep(3)
        mark("game idle keyboard up")
        sleep(20)
        burst(app, 5000, "a")
        burst(app, 6000, "b")
        mark("game idle full scrollback")
        sleep(20)
        hideKeyboard(app)
        app.navigationBars.buttons["Map"].tap()
        sleep(3)
        mark("map in front idle")
        sleep(15)
        mark("over")
    }

    // MARK: 3. What interrupts a phone

    @MainActor
    func testInterruptions() {
        walk = "interrupted"
        control("/user?name=Annika&password=lantern")
        let app = start()
        // A wrong password kept in the profile
        addTown(app, character: "Annika", password: "wrongone")
        open(app)
        sleep(8)
        shot(app, "wrong-password")
        send(app, "lantern")
        sleep(5)
        shot(app, "right-password-typed")
        if !waitForText(app, ["town guard"], timeout: 10) { note("not in the world after the right password") }

        // Turned while typing
        let input = app.textFields["Command"]
        input.tap()
        input.typeText("say half a line")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        shot(app, "turned-while-typing")
        note("after the turn the line holds: \(input.value ?? "nothing"), keyboard \(app.keyboards.firstMatch.exists)")
        app.typeText(" and the rest")
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        shot(app, "turned-back")
        note("turned back the line holds: \(input.value ?? "nothing"), keyboard \(app.keyboards.firstMatch.exists)")
        if app.keyboards.firstMatch.exists { app.typeText("\n") }
        sleep(1)

        // Another app in front for a moment, as a call is, while text comes
        send(app, "fight 20 10")
        input.tap()
        input.typeText("half typed")
        away(app, seconds: 8, other: "com.apple.Preferences")
        app.activate()
        sleep(2)
        shot(app, "back-from-another-app")
        note("back, the line holds: \(input.value ?? "nothing"), keyboard \(app.keyboards.firstMatch.exists)")
        sleep(12)

        // Away long enough for iOS to pause the app
        send(app, "fight 100 4")
        away(app, seconds: 100)
        shot(XCUIApplication(bundleIdentifier: "com.apple.springboard"), "home-after-100-s")
        mark("back after 100 s")
        app.activate()
        for wait in [1, 3, 6] as [UInt32] {
            sleep(wait)
            shot(app, "back-after-100-s-\(wait)")
        }
        note("told after: \(control("/told"))")

        // The connection stands still, as Wi-Fi lost does
        if !waitForText(app, ["town guard"], timeout: 2) { note("the room is off the screen") }
        control("/stall?s=40")
        send(app, "look")
        sleep(4)
        shot(app, "stalled-4-s")
        send(app, "score")
        sleep(12)
        shot(app, "stalled-20-s")
        sleep(30)
        shot(app, "stall-over")

        // The connection drops, and the game is still there
        control("/drop")
        sleep(1)
        shot(app, "dropped")
        sleep(6)
        shot(app, "dropped-later")
        let again = app.buttons["Reconnect to \(Self.town)"].firstMatch
        if again.exists { again.tap() }
        sleep(6)
        shot(app, "reconnected")

        // The game is down
        control("/down")
        sleep(3)
        shot(app, "game-down")
        if again.exists { again.tap() }
        sleep(5)
        shot(app, "game-down-tried")
        send(app, "look")
        sleep(3)
        shot(app, "typed-while-down")
        control("/up")
        if again.exists { again.tap() }
        sleep(6)
        shot(app, "game-up-again")
        backToList(app)
        sleep(1)
        shot(app, "my-games-at-the-end")
    }

    /// A game that is down as it is first opened, one whose name does not exist, and one that never answers
    @MainActor
    func testNotThere() {
        walk = "not-there"
        control("/down")
        let app = start()
        addTown(app)
        open(app)
        for wait in [2, 6] as [UInt32] {
            sleep(wait)
            shot(app, "down-\(wait)")
        }
        control("/up")
        backToList(app)
        for (name, address) in [("No such name", "no-such-game.invalid"), ("Never answers", "10.255.255.1")] {
            addAGame(app)
            let field = app.textFields["Name"]
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            field.tap()
            field.typeText(name)
            app.textFields["Address"].tap()
            app.textFields["Address"].typeText(address)
            app.buttons["Save"].tap()
            let row = profileRow(app, name)
            _ = row.waitForExistence(timeout: 10)
            row.tap()
            for wait in [3, 12, 40] as [UInt32] {
                sleep(wait)
                shot(app, "\(name.replacingOccurrences(of: " ", with: "-"))-\(wait)")
            }
            backToList(app)
        }
    }
}
