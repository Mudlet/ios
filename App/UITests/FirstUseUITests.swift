import XCTest

/// A new player's first use of the app, end to end, on real games over the internet rather than the fake engine: the
/// first start, a game from More games and one added by its address, the game's text, commands, the movement pad,
/// scrolling back, a drop and its reconnect, switching between the two, and a character of their own logged in by the
/// profile's stored password, still stored after the app starts again.
///
/// Aardwolf, from the games list, welcomes clients and lets anyone make a character; the test makes one of its own each
/// run, with a made-up name and password, as a new player would. Discworld is added by its address. Each step saves a
/// screenshot and the game's text as the screen shows it (`first-use-<n>-<step>`), so a run can be read as a player
/// would see it. It needs the internet and makes a character on a real game, so it runs only when asked for by name,
/// with `TEST_RUNNER_MUDLET_REAL_GAMES=1` ("Test" in `CONTRIBUTING.md`).
final class FirstUseUITests: UITestCase {
    static let listedGame = "Aardwolf"
    static let addedGame = "Discworld"
    static let addedHost = "discworld.starturtle.net"
    static let addedPort = "4242"

    /// Letters only, as many games refuse digits in a name, and different each run, so no run finds the last one's
    /// character
    static let character = "Mu" + random(6, alternating: ["bdfgklmnprstvz", "aeiou"])
    static let password = "Mu" + random(10, alternating: ["abcdefghjkmnpqrstuvwxyz23456789"])

    private static func random(_ count: Int, alternating sets: [String]) -> String {
        String((0..<count).map { sets[$0 % sets.count].randomElement() ?? "a" })
    }

    private var step = 0
    /// While the walkthrough scrolls back itself, when the jump to the newest is expected
    private var scrolledBackOnPurpose = false
    /// A prompt of hit points, which a game shows only in the world
    private static let hitPoints = "\\d+/\\d+ ?hp|<\\d+hp|\\[\\d+/\\d+hp"

    @MainActor
    func testANewPlayersFirstUseOnRealGames() throws {
        // Each run makes a character on a real game: run only when asked for by name, not with every test on each push
        // to main (app.yml sets it when only-testing names this test)
        guard ProcessInfo.processInfo.environment["MUDLET_REAL_GAMES"] == "1" else {
            throw XCTSkip("Plays real games over the internet: run with TEST_RUNNER_MUDLET_REAL_GAMES=1")
        }
        // The first start as a new install has it: the notifications' explanation, the tour and the callouts
        let app = XCUIApplication()
        // As on a phone with no keyboard attached, where the movement pad shows once the on-screen one is down: the
        // simulator reports the Mac's (`PadConditions`), and the reset stays last for `relaunchKeepingState`
        app.launchArguments += ["-probeTrace", "-ignoreHardwareKeyboard", "YES"] + Self.reset
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 60), "the app did not start")

        // 1. Launch
        let explanation = app.alerts["Allow notifications?"]
        if explanation.waitForExistence(timeout: 30) {
            shot(app, "notifications-explained")
            explanation.buttons["Continue"].tap()
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let allow = springboard.buttons["Allow"]
            if allow.waitForExistence(timeout: 10) {
                shot(springboard, "notifications-ios-asks")
                allow.tap()
            }
        } else {
            note("No notifications explanation on the first start")
        }
        let listed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", Self.listedGame)).firstMatch
        XCTAssertTrue(app.navigationBars["Profiles"].waitForExistence(timeout: 30))
        shot(app, "profile-list")
        scrollTo(listed, in: app)
        XCTAssertTrue(listed.waitForExistence(timeout: 10), "\(Self.listedGame) is not in More games")
        shot(app, "games-list-\(Self.listedGame)")
        let about = app.buttons["About \(Self.listedGame)"]
        var connected = Date()
        if about.exists {
            about.tap()
            XCTAssertTrue(app.buttons["Connect"].waitForExistence(timeout: 10))
            shot(app, "listed-game-detail")
            connected = Date()
            app.buttons["Connect"].tap()
        } else {
            note("No About button on the listed game")
            listed.tap()
        }

        // 2. Connect to the listed game, through the tour a first game shows
        XCTAssertTrue(
            app.navigationBars[Self.listedGame].waitForExistence(timeout: 180), "the game screen did not open")
        let opening = Int(Date().timeIntervalSince(connected))
        if opening > 5 {
            note("The game screen took \(opening) s to open after Connect")
        }
        takeTheTour(app)
        XCTAssertTrue(waitForText(app, ["name", "welcome", "aardwolf"], timeout: 60), "no text from the game")
        shot(app, "connected-\(Self.listedGame)")

        // 4, first half. A character of the player's own, made as the game asks
        try createCharacter(app)
        shot(app, "in-the-world")

        // 3. Commands, the movement pad, scrolling back
        let beforeTheLook = newestText(app)
        send(app, "look")
        waitForChange(app, from: beforeTheLook, sent: "look")
        XCTAssertTrue(waitForText(app, ["exits", "\\[ "], after: "look", timeout: 30), "look showed no room")
        shot(app, "look")
        walkWithThePad(app)
        scrollBack(app)

        // A drop, from the game's side, and its reconnect
        send(app, "save")
        send(app, "quit")
        let lost = app.staticTexts["Connection to \(Self.listedGame) lost."]
        if lost.waitForExistence(timeout: 30) {
            shot(app, "dropped")
            // VoiceOver reads the banner's button with the game's name
            app.buttons["Reconnect to \(Self.listedGame)"].tap()
        } else {
            note("No banner after the game ended the connection")
            shot(app, "quit-no-banner")
            menu(app, "Reconnect to \(Self.listedGame)")
        }
        // In the newest lines alone: the first connection's prompt may still be on screen above them
        XCTAssertTrue(waitForText(app, ["name"], lines: 3, timeout: 60), "no name prompt after reconnecting")
        shot(app, "reconnected")

        // 4, second half. The character and password in the profile, so the next connection logs in by itself
        backToList(app)
        let row = profileRow(app, Self.listedGame)
        // The list keeps its place down in More games, where the game was found; the player's games are at its top
        for _ in 0..<10 where !row.exists { app.swipeDown() }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no profile was saved for \(Self.listedGame)")
        scrollTo(row, in: app)
        shot(app, "profile-list-with-game")
        row.swipeLeft()
        app.buttons["Edit"].firstMatch.tap()
        let character = app.textFields["Character"]
        scrollTo(character, in: app)
        XCTAssertTrue(character.waitForExistence(timeout: 10))
        character.tap()
        character.typeText(Self.character)
        let password = app.secureTextFields["Password"]
        password.tap()
        password.typeText(Self.password)
        shot(app, "editor-log-in")
        app.buttons["Save"].tap()
        declineSavingThePassword(app)

        // 2, second half. A game added by its address
        addByAddress(app)

        // Switching back to the listed game, whose new connection logs in by itself
        menu(app, "Games…")
        let switcher = app.collectionViews["gameSwitcher"]
        XCTAssertTrue(switcher.waitForExistence(timeout: 10), "no switcher")
        shot(app, "switcher")
        switcher.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", Self.listedGame)).firstMatch.tap()
        XCTAssertTrue(app.navigationBars[Self.listedGame].waitForExistence(timeout: 10), "did not switch")
        connectAnew(app)
        XCTAssertTrue(loggedIn(app), "the stored character and password did not log in")
        shot(app, "logged-in-by-the-profile")
        send(app, "quit")

        // The password still stored once the app starts again
        relaunchKeepingState(app)
        // The app opens again on the game it was showing, as Android's does, over Profiles, once the engine has started,
        // which on a real game took more than 10 s; and as it was left: not connected, after the quit
        let reopened = app.navigationBars[Self.listedGame].waitForExistence(timeout: 60)
        if reopened {
            note("The app opened again on \(Self.listedGame)")
            shot(app, "reopened-on-the-game")
            backToList(app)
        }
        let again = profileRow(app, Self.listedGame)
        for _ in 0..<10 where !again.exists { app.swipeDown() }
        XCTAssertTrue(again.waitForExistence(timeout: 30), "no \(Self.listedGame) on Profiles after a new start")
        scrollTo(again, in: app)
        again.swipeLeft()
        app.buttons["Edit"].firstMatch.tap()
        let stored = app.staticTexts["A password is stored for this game. Type a new one to replace it."]
        scrollTo(stored, in: app)
        XCTAssertTrue(stored.waitForExistence(timeout: 10), "the password was not kept")
        shot(app, "password-kept")
        app.buttons["Cancel"].tap()
        again.tap()
        // A tap on a game that is open only shows it
        if reopened {
            XCTAssertTrue(app.navigationBars[Self.listedGame].waitForExistence(timeout: 10), "did not show the game")
            connectAnew(app)
        }
        XCTAssertTrue(loggedIn(app), "after a new start the stored password did not log in")
        shot(app, "logged-in-after-a-new-start")
        send(app, "quit")
    }

    // MARK: The steps

    /// Connects the game shown again, for its profile to log in. The connection may have ended already, by the game as
    /// it waited for a name or by a quit: Disconnect is then off.
    @MainActor
    private func connectAnew(_ app: XCUIApplication) {
        app.buttons["Game"].tap()
        let disconnect = app.collectionViews.buttons["Disconnect from \(Self.listedGame)"]
        XCTAssertTrue(disconnect.waitForExistence(timeout: 10), "no Disconnect in the game menu")
        if disconnect.isEnabled {
            disconnect.tap()
            menu(app, "Reconnect to \(Self.listedGame)")
        } else {
            note("Not connected before the reconnect")
            app.collectionViews.buttons["Reconnect to \(Self.listedGame)"].tap()
        }
    }

    @MainActor
    private func takeTheTour(_ app: XCUIApplication) {
        guard app.staticTexts["Welcome to Mudlet!"].waitForExistence(timeout: 15) else {
            note("No tour on the first game")
            return
        }
        var page = 0
        while page < 10 {
            shot(app, "tour-\(page)")
            if app.buttons["Finish"].exists {
                app.buttons["Finish"].tap()
                return
            }
            guard app.buttons["Next"].exists else { break }
            app.buttons["Next"].tap()
            page += 1
        }
        if app.buttons["Skip tour"].exists { app.buttons["Skip tour"].tap() }
    }

    /// The answers a new character's questions take, by what the game's newest lines ask, first match first. Aardwolf
    /// asks for the character's name, a password twice, whether to play as visually impaired (which turns colour off),
    /// then its class, subclass, race, sex and the like; anything this does not know fails the test with the game's
    /// text, which the attachments keep.
    private var creationAnswers: [(asks: [String], answer: String)] {
        [
            (["password.*(again|retype|confirm|verify)", "(retype|confirm|verify).*password"], Self.password),
            (["password"], Self.password),
            // Before the yes to any other question that ends in [y/n]
            (["visually impaired", "\\(vi\\)"], "n"),
            (
                ["did i get that right", "is that (right|correct)", "are you sure", "really want", "[\\[(]y/n[\\])]"],
                "y"
            ),
            (
                ["what be thy name", "by what name", "your name", "name\\?", "enter.*name", "new character"],
                Self.character
            ),
            (["bright"], "y"),
            (["colou?r", "ansi"], "y"),
            (["subclass"], "soldier"),
            (["choose.*class", "select.*class", "class\\?", "class:"], "warrior"),
            // Before the race: Aardwolf asks for the gender "or 'back' to race selection"
            (["sex", "gender"], "male"),
            (["choose.*race", "select.*race", "race\\?", "race:"], "human"),
            (["alignment"], "good"),
            (["experience", "advice", "played.*mud", "mud.*before"], "1"),
            (["e-?mail"], ""),
            (["accept", "keep th(ese|is)", "reroll"], "y"),
            (["press (enter|return)", "hit (enter|return)", "continue", "\\[more", "<return>"], ""),
        ]
    }

    @MainActor
    private func createCharacter(_ app: XCUIApplication) throws {
        var asked = ""
        var refused = 0
        var unanswered = 0
        for round in 0..<45 {
            if inTheWorld(app) {
                note("Made \(Self.character) in \(round) answers")
                return
            }
            let newest = newestText(app)
            guard let answer = answer(to: newest) else {
                unanswered += 1
                if unanswered < 5 {
                    // The question may still be on its way, below a long list
                    sleep(3)
                    continue
                }
                keepText(app, "creation-stuck")
                XCTFail("No answer known for the game's question: \(newest)")
                return
            }
            unanswered = 0
            refused = newest == asked ? refused + 1 : 0
            if refused == 3 {
                keepText(app, "creation-refused")
                XCTFail("The game refused \"\(named(answer))\" three times: \(newest)")
                return
            }
            if round < 12 { shot(app, "create-\(round)") }
            send(app, answer)
            asked = newest
            waitForChange(app, from: newest, sent: answer)
        }
        keepText(app, "creation-too-long")
        XCTFail("\(Self.character) was not in the world after 45 rounds")
    }

    /// The answer to the newest line's question, or else to the lines before it: Aardwolf's explanations above a question
    /// name other choices ("turn off color" above whether to play as visually impaired)
    private func answer(to text: String) -> String? {
        let question = text.split(separator: "\n").last.map(String.init) ?? text
        return answer(matching: question) ?? answer(matching: text)
    }

    private func answer(matching text: String) -> String? {
        let lower = text.lowercased()
        return creationAnswers.first { asks, _ in
            asks.contains { lower.range(of: $0, options: .regularExpression) != nil }
        }?.answer
    }

    /// In the world once the game answers `score` with the character's name, or shows a prompt of hit points
    @MainActor
    private func inTheWorld(_ app: XCUIApplication) -> Bool {
        let newest = newestText(app).lowercased()
        return newest.range(of: Self.hitPoints, options: .regularExpression) != nil
            || newest.contains("adventurers guild") || newest.contains("you are now")
    }

    /// Logged in once `score`, sent after what the game shows first, answers with the character's name in the lines after
    /// it (those before hold the name the profile sent, and any refusal of its password), or the game's newest lines end
    /// in its prompt of hit points
    @MainActor
    private func loggedIn(_ app: XCUIApplication) -> Bool {
        sleep(10)
        for _ in 0..<3 {
            // Past a "press return" or the news a game shows first
            send(app, "")
            sleep(3)
        }
        send(app, "score")
        let name = Self.character.lowercased()
        let deadline = Date().addingTimeInterval(30)
        repeat {
            let lines = newestText(app, lines: 40).lowercased().split(separator: "\n")
            let sent = lines.lastIndex { endsIn("score", $0) }
            if let sent, lines[(sent + 1)...].contains(where: { $0.contains(name) }) { return true }
            // A score sheet taller than the screen pushes the command away: the prompt of hit points is the world's
            if lines.suffix(3).contains(where: { $0.range(of: Self.hitPoints, options: .regularExpression) != nil }) {
                return true
            }
            sleep(2)
        } while Date() < deadline
        keepText(app, "not-logged-in")
        return false
    }

    @MainActor
    private func probeTheMenu(_ app: XCUIApplication) {
        let trace = app.buttons["trace"]
        for mode in 0..<4 {
            trace.tap()
            sleep(1)
            app.buttons.matching(NSPredicate(format: "label == 'Movement pad design'")).firstMatch.tap()
            let start = Date()
            var looks: [String] = []
            while Date().timeIntervalSince(start) < 5 {
                let there = app.buttons["Classic"].exists
                looks.append("\(String(format: "%.1f", Date().timeIntervalSince(start)))\(there ? "y" : "n")")
            }
            shot(app, "probe-menu-\(mode)")
            print("PROBE \(mode) looks: \(looks.joined(separator: " "))")
            if app.buttons["Classic"].exists { app.buttons["Swipe"].firstMatch.tap() }
            sleep(1)
            print("PROBE \(mode) trace: \(trace.label)")
        }
    }

    @MainActor
    private func walkWithThePad(_ app: XCUIApplication) {
        // Down, so the keyboard leaves the pad room
        let hide = app.buttons["Hide the keyboard"]
        if hide.exists {
            hide.tap()
        } else {
            note("No Hide the keyboard button on the input line")
            app.swipeDown()
        }
        // The swipe may scroll the console back: the test's doing, not the app's
        let jump = jumpToNewest(app)
        if jump.exists {
            jump.tap()
            sleep(1)
        }
        let pad = app.otherElements["movementPad"]
        guard pad.waitForExistence(timeout: 5) else {
            note("No movement pad on the game screen")
            shot(app, "no-movement-pad")
            return
        }
        shot(app, "movement-pad")
        probeTheMenu(app)
        // The design is a picker in the pad's menu, both named "Movement pad design": with a game's own switches in the
        // menu too, the picker can show as a submenu of its own, the second of the name
        let classic = app.buttons["Classic"]
        let design = app.buttons.matching(NSPredicate(format: "label == 'Movement pad design'"))
        design.firstMatch.tap()
        if !classic.waitForExistence(timeout: 5) && design.count > 1 {
            note("The movement pad's designs are in a submenu of its menu")
            shot(app, "design-submenu")
            design.element(boundBy: design.count - 1).tap()
            _ = classic.waitForExistence(timeout: 5)
        }
        guard classic.exists else {
            note("The movement pad's design menu did not open")
            shot(app, "no-design-menu")
            return
        }
        classic.tap()
        let ways = ["north", "south", "east", "west"].map { app.buttons["Go \($0)"] }
        guard let way = ways.first(where: \.exists) else {
            note("The classic pad shows no direction")
            return
        }
        way.tap()
        sleep(3)
        shot(app, "walked-with-the-pad")
    }

    @MainActor
    private func scrollBack(_ app: XCUIApplication) {
        scrolledBackOnPurpose = true
        defer { scrolledBackOnPurpose = false }
        for _ in 0..<4 { send(app, "help") }
        sleep(3)
        // The game's own windows scroll too, and can come first
        let console = app.scrollViews.containing(.staticText, identifier: "consoleLine").firstMatch
        console.swipeDown()
        console.swipeDown()
        shot(app, "scrolled-back")
        send(app, "look")
        let jump = jumpToNewest(app)
        if jump.waitForExistence(timeout: 15) {
            shot(app, "new-lines-below")
            jump.tap()
            // The lines it jumps to are drawn after the tap returns
            sleep(1)
        } else {
            note("Scrolled back, new lines showed no jump to them")
        }
        shot(app, "back-at-the-newest")
    }

    /// iOS offers to keep a password typed into a password field in its own Passwords, in a sheet over the app
    @MainActor
    private func declineSavingThePassword(_ app: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<5 {
            for owner in [app, springboard] where owner.buttons["Not Now"].exists {
                note("iOS offered to save the game's password in Passwords")
                shot(owner, "ios-offers-to-save-the-password")
                owner.buttons["Not Now"].tap()
                return
            }
            sleep(1)
        }
    }

    @MainActor
    private func addByAddress(_ app: XCUIApplication) {
        backToList(app)
        let add = app.buttons["Add a game"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText(Self.addedGame)
        let port = app.textFields["Port"]
        port.tap()
        port.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        let shown = port.value as? String ?? ""
        port.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: shown.count) + Self.addedPort)
        app.textFields["Address"].tap()
        app.textFields["Address"].typeText(Self.addedHost)
        shot(app, "add-a-game")
        app.buttons["Save"].tap()
        let row = profileRow(app, Self.addedGame)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the added game is not in the list")
        row.tap()
        XCTAssertTrue(app.navigationBars[Self.addedGame].waitForExistence(timeout: 180))
        XCTAssertTrue(waitForText(app, ["discworld", "name", "login"], timeout: 60), "no text from \(Self.addedGame)")
        shot(app, "connected-\(Self.addedGame)")
        let callout = app.descendants(matching: .any)["featureCallout"]
        if callout.exists { shot(app, "callout-two-games") }
    }

    // MARK: Helpers

    /// Typed into the input line as it settles: a game's echo off or on swaps the command line and the Password field a
    /// moment after its prompt, and a tap on a field on its way out gives neither the focus
    @MainActor
    private func send(_ app: XCUIApplication, _ line: String) {
        for _ in 0..<5 {
            guard let input = settledInput(app) else { break }
            input.tap()
            let focused = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: input)
            guard XCTWaiter().wait(for: [focused], timeout: 3) == .completed, input.exists else { continue }
            input.typeText(line + "\n")
            return
        }
        keepText(app, "no-input-line")
        XCTFail("The input line did not take the keyboard to send \"\(named(line))\"")
    }

    /// What was sent, for a failure's message, which a public run shows: never the password
    private func named(_ line: String) -> String {
        line == Self.password ? "the password" : line
    }

    /// The command line or the Password field, once the same one has shown for a second
    @MainActor
    private func settledInput(_ app: XCUIApplication) -> XCUIElement? {
        let fields = [app.textFields["Command"], app.secureTextFields["Password"]]
        let deadline = Date().addingTimeInterval(15)
        repeat {
            if let shown = fields.first(where: \.exists) {
                sleep(1)
                if shown.exists && fields.filter(\.exists).count == 1 { return shown }
            } else {
                sleep(1)
            }
        } while Date() < deadline
        return nil
    }

    /// An item of the game's menu, looked for in the list UIKit shows a menu as: a lost connection's banner has a
    /// Reconnect of the same name
    @MainActor
    private func menu(_ app: XCUIApplication, _ item: String) {
        app.buttons["Game"].tap()
        let button = app.collectionViews.buttons[item]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "no \(item) in the game menu")
        button.tap()
    }

    /// The button back to the newest text: a count of the lines that came since, or none when the console left the
    /// newest with nothing new below
    @MainActor
    private func jumpToNewest(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(
            NSPredicate(format: "label ENDSWITH 'new lines' OR label ENDSWITH 'new line' OR label == 'Jump to newest'")
        ).firstMatch
    }

    /// The game's newest lines on screen, joined, back at the newest first if the console has left them, as a player
    /// would tap the jump to them
    @MainActor
    private func newestText(_ app: XCUIApplication, lines: Int = 6) -> String {
        let jump = jumpToNewest(app)
        if jump.exists && !scrolledBackOnPurpose {
            note("The console left the newest text by itself: \(jump.label)")
            shot(app, "left-the-newest")
            jump.tap()
            // The lines it jumps to are drawn after the tap returns
            sleep(1)
        }
        let written = consoleLines(app).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return written.suffix(lines).joined(separator: "\n")
    }

    /// The console's lines on screen, read in one snapshot: asked for one by one, a line the game pushes away while
    /// they are read fails the test, and each takes a third of a second
    @MainActor
    private func consoleLines(_ app: XCUIApplication) -> [String] {
        // A snapshot of a screen of a game's long lists can fail: tried again, then the lines asked for one by one
        var taken: XCUIElementSnapshot?
        for _ in 0..<3 where taken == nil {
            do {
                taken = try app.snapshot()
            } catch {
                print("first use: the screen's snapshot failed: \(error)")
                sleep(1)
            }
        }
        guard let screen = taken else {
            return app.staticTexts.matching(identifier: "consoleLine").allElementsBoundByIndex.compactMap {
                $0.exists ? $0.label : nil
            }
        }
        var lines: [String] = []
        func collect(_ element: XCUIElementSnapshot) {
            if element.identifier == "consoleLine" {
                lines.append(element.label)
            } else {
                element.children.forEach(collect)
            }
        }
        collect(screen)
        return lines
    }

    /// Whether one of the patterns comes in the newest lines, or in those after the command `sent` while it is on
    /// screen: the text from before it may match too
    @MainActor
    private func waitForText(
        _ app: XCUIApplication, _ patterns: [String], after sent: String? = nil, lines count: Int = 30,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            var lines = newestText(app, lines: count).lowercased().split(separator: "\n")
            if let sent, let command = lines.lastIndex(where: { endsIn(sent, $0) }) {
                lines.removeFirst(command + 1)
            }
            let text = lines.joined(separator: "\n")
            if patterns.contains(where: { text.range(of: $0, options: .regularExpression) != nil }) { return true }
            sleep(2)
        } while Date() < deadline
        keepText(app, "waited-for-\(patterns.first ?? "")")
        return false
    }

    /// Until the game answers what was sent: the text changes at once with its echo, and an echo alone leaves the
    /// question the newest, to be answered twice
    @MainActor
    private func waitForChange(_ app: XCUIApplication, from text: String, sent: String) {
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            let newest = newestText(app)
            let last = newest.split(separator: "\n").last ?? ""
            if newest != text && (sent.isEmpty || !endsIn(sent, last)) { break }
            sleep(1)
        }
        // The rest of the game's answer
        sleep(2)
    }

    /// Whether a line of the game's text ends in the command, as its echo does, on a line of its own or after a prompt,
    /// which may end without a space
    private func endsIn(_ command: String, _ line: Substring) -> Bool {
        let shown = line.lowercased().trimmingCharacters(in: .whitespaces)
        guard !command.isEmpty, shown.hasSuffix(command.lowercased()) else { return false }
        return shown.dropLast(command.count).last.map { !$0.isLetter && !$0.isNumber } ?? true
    }

    /// A screenshot and the game's text on screen, numbered in the walkthrough's order
    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        step += 1
        let label = String(format: "first-use-%02d-%@", step, name)
        screenshot(app, named: label)
        keepText(app, label)
    }

    @MainActor
    private func keepText(_ app: XCUIApplication, _ name: String) {
        let lines = consoleLines(app)
        guard !lines.isEmpty else { return }
        let text = XCTAttachment(string: lines.joined(separator: "\n"))
        text.name = name + ".txt"
        text.lifetime = .keepAlways
        add(text)
    }

    /// What a player would find odd, kept for the run's reader without failing it
    @MainActor
    private func note(_ text: String) {
        print("first use: \(text)")
        let attachment = XCTAttachment(string: text)
        attachment.name = String(format: "first-use-note-%02d.txt", step)
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
