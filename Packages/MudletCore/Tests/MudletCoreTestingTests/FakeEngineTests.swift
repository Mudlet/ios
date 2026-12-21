import MudletCore
import MudletCoreTesting
import Testing

@MainActor
@Suite struct FakeEngineTests {
    let frontend = RecordingFrontend()
    let engine: FakeEngine

    init() {
        engine = FakeEngine(game: .demo, frontend: frontend)
        engine.now = { 1000 }
    }

    @Test func fakeTextRunsCountUtf16() {
        let text = FakeText("é😀", fg: 1).plus("x", fg: 2, attributes: .bold)
        #expect(text.text == "é😀x")
        #expect(text.runs == [ColorRun(start: 0, length: 3, fg: 1), ColorRun(start: 3, length: 1, fg: 2, attributes: .bold)])
    }

    @Test func connectGreetsWithColours() {
        engine.connectTo(host: "game.example", port: 4000, tls: nil)
        #expect(engine.connection == .connected)
        #expect(frontend.events.prefix(2) == [
            .status(key: "connection", value: "connecting game.example:4000"),
            .status(key: "connection", value: "connected"),
        ])
        #expect(frontend.lineTexts == ["Welcome to Fake MUD!", "", "What is your name? "])
        guard case let .line(_, runs, isPrompt, time, lineId) = frontend.events[2] else {
            Issue.record("no line")
            return
        }
        #expect(runs[1] == ColorRun(start: 11, length: 8, fg: 11, attributes: .bold))
        #expect(!isPrompt && time == 1000 && lineId == 1)
    }

    // A console's size the app sets, as a pinch does, comes back in the windows, as the engine reports it
    @Test func aConsolesFontSizeComesBackInTheWindows() {
        engine.connectTo(host: "h", port: 23, tls: nil)
        engine.send("ann")
        engine.send("secret")
        #expect(engine.runLua(ConsoleZoom.setFontSizeLua("chat", size: 14)))
        guard case let .windows(windows, _, _) = frontend.events.last else {
            Issue.record("no windows")
            return
        }
        #expect(windows.first { $0.name == "chat" }?.fontSize == 14)
        engine.luaReaches = false
        #expect(!engine.runLua(ConsoleZoom.setFontSizeLua("chat", size: 16)))
        #expect(frontend.events.last == .status(key: "luaResult", value: ""))
    }

    @Test func loginHidesThePassword() {
        engine.connectTo(host: "h", port: 23, tls: nil)
        engine.send("ann")
        #expect(frontend.events.last == .hiddenInput(true))
        frontend.removeAll()
        engine.sendHidden("secret")
        #expect(engine.sentHidden == ["secret"])
        #expect(frontend.events.first == .hiddenInput(false))
        #expect(!frontend.lineTexts.contains("secret"))
        #expect(frontend.lineTexts.first == "Welcome back.")
        #expect(engine.history() == ["ann"])
    }

    @Test func aLaterStepComesAfterItsDelay() async throws {
        engine.connectTo(host: "h", port: 23, tls: nil)
        engine.send("ann")
        engine.sendHidden("secret")
        frontend.removeAll()
        engine.send("sudo")
        #expect(frontend.lineTexts.last == "Password: ")
        #expect(!frontend.events.contains(.hiddenInput(true)))
        // Waited for, not slept past: the step comes on the main actor, which on Linux waits for a thread of the pool
        // the other suites' long tests hold, for 15 s and more
        let deadline = ContinuousClock.now + .seconds(120)
        while frontend.events.last != .hiddenInput(true), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(frontend.events.last == .hiddenInput(true))
    }

    @Test func aPasswordWhilePlayingStaysHiddenUntilTheGameAnswers() async throws {
        engine.connectTo(host: "h", port: 23, tls: nil)
        engine.send("ann")
        engine.sendHidden("secret")
        frontend.removeAll()
        engine.send("sudo")
        // Waited for, as in aLaterStepComesAfterItsDelay
        let deadline = ContinuousClock.now + .seconds(120)
        while frontend.events.last != .hiddenInput(true), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        frontend.removeAll()
        engine.sendHidden("again")
        #expect(engine.sentHidden.last == "again")
        #expect(!frontend.events.contains(.hiddenInput(false)))
        while !frontend.lineTexts.contains("Password accepted."), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(frontend.events.first == .hiddenInput(false))
        #expect(frontend.lineTexts.contains("Password accepted."))
    }

    @Test func commandsAreEchoedAndAnswered() {
        let game = FakeGame(responses: ["look": [.line("A room")]], otherwise: [.line("Huh?")])
        engine.game = game
        engine.connectTo(host: "h", port: 23, tls: nil)
        engine.send("look")
        engine.send("dance")
        #expect(frontend.lineTexts == ["look", "A room", "dance", "Huh?"])
        #expect(engine.history() == ["dance", "look"])
        #expect(engine.complete("lo", fromHistory: true) == "look")
        #expect(engine.complete("lo", fromHistory: false) == "")
    }

    @Test func windowLinesReachTheirWindow() {
        engine.play([.windowLine(window: "chat", "one"), .windowLine(window: "chat", "two")])
        let text = engine.windowText("chat", first: -1, count: 5)
        #expect(text?.lineCount == 2)
        #expect(text?.first == 1)
        #expect(text?.rows.map(\.text) == ["two"])
        #expect(text?.rows.first?.runs.first?.fg != -1)
        #expect(engine.windowText("nowhere", first: 0, count: 1) == nil)
        guard case let .windowText(window, sent) = frontend.events.last else {
            Issue.record("no windowText")
            return
        }
        #expect(window == "chat" && sent.rows.map(\.text) == ["one", "two"])
    }

    @Test func theGameCanCloseTheConnection() {
        engine.connectTo(host: "h", port: 23, tls: nil)
        engine.send("ann")
        engine.sendHidden("pw")
        engine.send("quit")
        #expect(engine.connection == .disconnected)
        #expect(frontend.statuses["connection"] == "disconnected")
        engine.send("look")
        #expect(frontend.statuses["sendError"] == "not connected")
        engine.connectTo(host: "h", port: 23, tls: nil)
        #expect(frontend.statuses["connection"] == "connected")
    }

    @Test func aDisconnectEndsHiddenInput() {
        engine.connectTo(host: "h", port: 23, tls: nil)
        engine.send("ann")
        engine.disconnectFromGame()
        #expect(frontend.events.suffix(2) == [.hiddenInput(false), .status(key: "connection", value: "disconnected")])
    }

    @Test func buttonsSendTheirNames() throws {
        engine.connectTo(host: "h", port: 23, tls: nil)
        engine.send("ann")
        engine.sendHidden("pw")
        try engine.pressButton(2)
        #expect(engine.sent.last == "look")
        #expect(throws: EngineRefusal("unknown")) { try engine.pressButton(99) }
    }

    @Test func linksAreLookedUp() throws {
        engine.links[1] = ConsoleLink(tooltip: "go north")
        #expect(try engine.link(window: "", id: 1).tooltip == "go north")
        #expect(throws: EngineRefusal("unknown")) { try engine.link(window: "", id: 4) }
        engine.links[3] = ConsoleLink(disabled: true)
        #expect(throws: EngineRefusal("disabled")) { try engine.followLink(window: "main", id: 3, item: nil) }
    }

    @Test func theDemosLinksSendTheirCommands() throws {
        engine.connectTo(host: "game.example", port: 4000, tls: nil)
        engine.send("Ann")
        engine.sendHidden("pw")
        #expect(try engine.link(window: "", id: 2).items.map(\.label) == ["Go south", "Look around"])
        try engine.followLink(window: "", id: 1, item: nil)
        #expect(engine.sent.last == "north")
        try engine.followLink(window: "", id: 2, item: 1)
        #expect(engine.sent.last == "look")
        try engine.followLink(window: "", id: 2, item: 5)
        #expect(engine.sent.last == "look")
    }

    @Test func whatTheFakeLacksIsRefusedByName() {
        #expect(throws: EngineRefusal("the fake engine has no downloadMap()")) { try engine.downloadMap() }
        #expect(engine.calls == ["downloadMap()"])
    }

    @Test func settingsKeepTheirKinds() throws {
        engine.configValues = ["mapRoomSize": .double(5), "showSentText": .bool(true)]
        let refused = try engine.setSettings(["mapRoomSize": .double(7), "showSentText": .string("x"), "nope": .bool(true)])
        #expect(refused == ["showSentText": "wrong type", "nope": "unknown key"])
        #expect(try engine.settings(["mapRoomSize", "nope"]) == ["mapRoomSize": .double(7)])
    }

    @Test func settingsOfEachKindAreTaken() throws {
        engine.configValues = ["wrapAt": .int(80), "order": .list([.string("a")]), "colours": .map(["fg": .int(1)])]
        let refused = try engine.setSettings([
            "wrapAt": .int(100), "order": .list([.string("b")]), "colours": .map(["fg": .int(2)]),
        ])
        #expect(refused.isEmpty)
        #expect(engine.configValues["wrapAt"] == .int(100))
        #expect(try engine.setSettings(["wrapAt": .double(1)]) == ["wrapAt": "wrong type"])
    }

    @Test func aDismissedPasswordPromptTakesTheNextLineAsThePassword() {
        engine.connectTo(host: "h", port: 23, tls: nil)
        engine.send("ann")
        engine.dismissHidden()
        frontend.removeAll()
        engine.send("secret")
        #expect(frontend.lineTexts.contains("Welcome back."))
    }

    @Test func aLineSentAtTheHiddenPromptEndsTheHiding() {
        engine.connectTo(host: "h", port: 23, tls: nil)
        engine.send("ann")
        frontend.removeAll()
        engine.send("secret")
        #expect(frontend.events.contains(.hiddenInput(false)))
        #expect(frontend.lineTexts.contains("Welcome back."))
        #expect(!frontend.lineTexts.contains("secret"))
        #expect(engine.history() == ["ann"])
        engine.dismissHidden()
        #expect(frontend.statuses["sendError"] == "input is not hidden")
    }

    @Test func errorsKeepCountingAfterAClear() {
        engine.addError("a")
        engine.clearErrorConsole()
        engine.addError("b")
        #expect(engine.errorConsole().map(\.n) == [2])
    }
}

@MainActor
@Suite struct FakeEngineControlTests {
    let host = RecordingEngineHost()
    let control: FakeEngineControl

    init() {
        control = FakeEngineControl(host: host, profiles: [
            Profile(name: "Alpha", host: "alpha.example", port: 4000),
            Profile(name: "Beta", host: "beta.example"),
        ])
    }

    @Test func aFailedStartClosesWithItsReasonLast() throws {
        try control.openProfile("alpha", passwords: ProfilePasswords(), connect: false, alongside: false)
        let frontend = try #require(host.frontends["Alpha"])
        control.failStart("Alpha", error: "the profile could not be read")
        #expect(frontend.statuses["profile"] == "start failed (1): the profile could not be read")
        #expect(host.events.last == .closed("Alpha"))
        #expect(!host.events.contains(.state("Alpha", .closing)))
        #expect(control.session("Alpha") == nil)
    }

    @Test func openingConnectsAndTellsTheHost() throws {
        try control.openProfile("alpha", passwords: ProfilePasswords(game: "pw"), connect: true, alongside: false)
        #expect(host.events == [.opened("Alpha", state: .starting, passwordGiven: true), .state("Alpha", .loaded)])
        let frontend = try #require(host.frontends["Alpha"])
        #expect(frontend.statuses["profile"] == "Alpha loaded")
        #expect(frontend.statuses["connection"] == "connected")
        #expect(control.front == "Alpha")
    }

    @Test func openingAnotherClosesTheFirstUnlessAlongside() throws {
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: false)
        try control.openProfile("Beta", passwords: ProfilePasswords(), connect: false, alongside: true)
        #expect(control.open.map(\.name) == ["Alpha", "Beta"])
        try control.openProfile("Beta", passwords: ProfilePasswords(), connect: false, alongside: true)
        #expect(control.open.map(\.name) == ["Alpha", "Beta"])
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: false)
        #expect(control.open.map(\.name) == ["Alpha"])
        #expect(host.events.contains(.closed("Beta")))
        #expect(control.profiles().map(\.name) == ["Alpha", "Beta"])
    }

    @Test func openingAnOpenProfileAlongsideGivesItsPasswords() throws {
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: true)
        try control.openProfile("alpha", passwords: ProfilePasswords(game: "pw"), connect: false, alongside: true)
        #expect(control.open.map(\.name) == ["Alpha"])
        #expect(control.passwordsGiven == ProfilePasswords(game: "pw"))
        #expect(host.events.last == .passwordGiven("Alpha", true))
    }

    @Test func anOpenRefusalIsThrownAndOpensNothing() throws {
        control.openRefusal = EngineRefusal("refused")
        #expect(throws: EngineRefusal.self) {
            try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: true)
        }
        #expect(control.open.isEmpty)
        #expect(host.events.isEmpty)
    }

    @Test func closingDisconnects() throws {
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: true, alongside: false)
        let engine = try #require(control.session("Alpha"))
        try control.closeProfile("Alpha")
        #expect(engine.connection == .disconnected)
        #expect(host.events.suffix(2) == [.state("Alpha", .closing), .closed("Alpha")])
        #expect(throws: EngineRefusal("Alpha is not open")) { try control.closeProfile("Alpha") }
    }

    @Test func savingCreatesOrUpdatesIgnoringCase() throws {
        try control.saveProfile(Profile(name: "beta", host: "new.example"))
        #expect(control.profiles().map(\.name) == ["Beta", "Alpha"])
        #expect(control.profiles()[0].host == "new.example")
        try control.saveProfile(Profile(name: "Gamma"))
        #expect(control.profiles().count == 3)
        #expect(throws: EngineRefusal("a profile needs a name")) { try control.saveProfile(Profile(name: "")) }
    }

    @Test func anOpenProfileIsNotDeleted() throws {
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: false)
        #expect(throws: EngineRefusal("Alpha is open")) { try control.deleteProfile("Alpha", onlyUnused: false) }
        try control.deleteProfile("Beta", onlyUnused: false)
        #expect(control.profiles().map(\.name) == ["Alpha"])
    }

    @Test func theFrontIsNamedAsTheProfileIs() throws {
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: false)
        try control.openProfile("Beta", passwords: ProfilePasswords(), connect: false, alongside: true)
        control.setFront("alpha")
        #expect(control.front == "Alpha")
        try control.closeProfile("Alpha")
        #expect(control.front == "Beta")
    }

    @Test func openingTheOpenProfileAloneKeepsItsSession() throws {
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: true, alongside: false)
        let engine = try #require(control.session("Alpha"))
        try control.openProfile("alpha", passwords: ProfilePasswords(), connect: true, alongside: false)
        #expect(control.session("Alpha") === engine)
        #expect(engine.connection == .connected)
        #expect(!host.events.contains(.closed("Alpha")))
    }

    @Test func openingTheOpenProfileAgainGivesItsPasswordAndConnects() throws {
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: false)
        let engine = try #require(control.session("Alpha"))
        try control.openProfile("alpha", passwords: ProfilePasswords(game: "pw"), connect: true, alongside: false)
        #expect(host.events.last == .passwordGiven("Alpha", true))
        #expect(engine.connection == .connected)
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: true)
        #expect(host.events.last == .passwordGiven("Alpha", false))
    }

    @Test func connectingAnOpenProfileAlongsideListsItFirst() throws {
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: false)
        try control.openProfile("Beta", passwords: ProfilePasswords(), connect: false, alongside: true)
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: true)
        #expect(control.profiles().map(\.name) == ["Beta", "Alpha"])
        control.setFront("Beta")
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: true, alongside: true)
        #expect(control.profiles().map(\.name) == ["Alpha", "Beta"])
        #expect(control.open.map(\.name) == ["Alpha", "Beta"])
        // The front is the host's to set
        #expect(control.front == "Beta")
    }

    @Test func onlyUnusedLeavesAUsedProfile() throws {
        control.usedProfiles = ["alpha"]
        try control.deleteProfile("Alpha", onlyUnused: true)
        #expect(control.profiles().map(\.name) == ["Alpha", "Beta"])
        try control.deleteProfile("Beta", onlyUnused: true)
        try control.deleteProfile("Alpha", onlyUnused: false)
        #expect(control.profiles().isEmpty)
    }

    @Test func aScriptsFilePickIsAskedAndAnswered() {
        let id = control.askForFile(folder: true, title: "Pick a folder", location: "/home")
        #expect(host.events == [.filePick(id: id, folder: true, title: "Pick a folder", location: "/home")])
        #expect(control.pendingPick == id)
        control.answerFilePick(id: id, path: "/home/maps")
        #expect(control.pickAnswers == [id: "/home/maps"])
        #expect(control.pendingPick == nil)
    }

    @Test func aNewerPickReplacesTheOlderAndStaleAnswersAreIgnored() {
        let older = control.askForFile()
        let newer = control.askForFile()
        #expect(newer != older)
        #expect(control.pickAnswers == [older: ""])
        let ended = host.events.filter { if case .filePickEnded = $0 { true } else { false } }
        #expect(ended == [.filePickEnded(id: older)])
        control.answerFilePick(id: older, path: "/late")
        #expect(control.pickAnswers == [older: ""])
        #expect(control.pendingPick == newer)
        control.answerFilePick(id: newer, path: "")
        #expect(control.pickAnswers == [older: "", newer: ""])
        control.answerFilePick(id: newer, path: "/again")
        #expect(control.pickAnswers[newer] == "")
        #expect(!host.events.contains(.filePickEnded(id: newer)))
    }

    @Test func aCloseWhileItsScriptWaitsForAFileIsRefused() throws {
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: false)
        let id = control.askForFile(profile: "Alpha")
        try control.closeProfile("Alpha")
        #expect(control.open.map(\.name) == ["Alpha"])
        #expect(control.pendingPick == id)
        #expect(host.events.suffix(2) == [.state("Alpha", .closing), .state("Alpha", .loaded)])
        #expect(host.frontends["Alpha"]?.statuses["profile"]?.hasPrefix("Alpha not closed: ") == true)
        try control.openProfile("Beta", passwords: ProfilePasswords(), connect: false, alongside: false)
        #expect(control.open.map(\.name) == ["Alpha"])
        control.answerFilePick(id: id, path: "/alpha")
        #expect(control.pickAnswers == [id: "/alpha"])
        try control.closeProfile("Alpha")
        #expect(control.open.isEmpty)
    }

    @Test func aPickOfAnotherProfileLeavesItsCloseAlone() throws {
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: false)
        try control.openProfile("Beta", passwords: ProfilePasswords(), connect: false, alongside: true)
        let id = control.askForFile(profile: "Beta")
        try control.closeProfile("Alpha")
        #expect(control.open.map(\.name) == ["Beta"])
        #expect(control.pendingPick == id)
    }

    @Test func stoppingEndsThePickWithNothingMoreTold() throws {
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: false)
        let id = control.askForFile(profile: "Alpha")
        let told = host.events.count
        control.stop()
        #expect(control.pickAnswers == [id: ""])
        #expect(control.pendingPick == nil)
        #expect(control.open.isEmpty)
        #expect(host.events.count == told)
        control.answerFilePick(id: id, path: "/late")
        #expect(control.pickAnswers == [id: ""], "an answer after the stop is ignored")
    }

    @Test func leavingTheFrontSaves() {
        control.setAppState(active: false, minimized: true)
        control.setAppState(active: false, minimized: false)
        #expect(control.saves == 1)
    }

    // As MudletEngine: one status `save` for each save, with a game open or none, leaving the front included; later,
    // as LiveEngineControl tells it on the main actor, so not from within the call that asked
    @Test func eachSaveIsAnsweredByItsStatus() async throws {
        control.save()
        #expect(host.events.isEmpty)
        await control.savesAnswered()
        #expect(host.events == [.engineStatus(key: "save", value: "saved")])
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: false)
        let before = host.events.count
        control.save()
        control.setAppState(active: false, minimized: false)
        #expect(host.events.count == before)
        await control.savesAnswered()
        #expect(
            host.events.dropFirst(before) == [
                .engineStatus(key: "save", value: "saved"), .engineStatus(key: "save", value: "saved"),
            ])
    }

    // As LiveEngineControl before its engine runs: what it is told is dropped, and no save answered
    @Test func anEngineNotRunningDropsWhatItIsTold() async {
        control.running = false
        control.setAppState(active: false, minimized: true)
        control.save()
        await control.savesAnswered()
        #expect(control.saves == 0)
        #expect(control.appState == (active: true, minimized: false))
        #expect(host.events.isEmpty)
        control.running = true
        control.setAppState(active: false, minimized: true)
        await control.savesAnswered()
        #expect(control.saves == 1)
        #expect(host.events == [.engineStatus(key: "save", value: "saved")])
    }

    // AwayFromScreen counts the engine's saves by MudletEngine's rule, which the fake keeps: the time is given back
    // with the last answer, not before. The test passes the answers on after the steps, as they arrive.
    nonisolated static let leavings: [(phases: [AwayFromScreen.Phase], saves: Int)] = [
        ([.inactive, .background], 2), ([.background], 2), ([.inactive, .background, .inactive, .background], 3),
        ([.inactive, .active, .background], 3),
    ]

    @Test(arguments: leavings)
    func awayFromScreenWaitsForTheEnginesLastAnswer(phases: [AwayFromScreen.Phase], saves: Int) async throws {
        let away = AwayFromScreen()
        for phase in phases {
            for step in away.phaseChanged(to: phase, connected: []) {
                switch step {
                case .appState(let active, let minimized): control.setAppState(active: active, minimized: minimized)
                case .save: control.save()
                case .askForTime, .giveBackTime, .warnOfSuspension: break
                }
            }
        }
        await control.savesAnswered()
        let answers = host.events.filter { $0 == .engineStatus(key: "save", value: "saved") }.count
        try #require(answers == saves)
        for answer in 1...answers {
            #expect(away.saveFinished(connected: []) == (answer == answers ? [.giveBackTime] : []))
        }
    }
}
