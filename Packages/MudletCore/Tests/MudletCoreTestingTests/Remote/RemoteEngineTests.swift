@testable import MudletCore
import MudletCoreTesting
import Testing

// Mudlet on a PC as the game's screen sees it
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RemoteEngineTests {
    private let wayIn = FakeWayIn()
    private let frontend = RecordingFrontend()
    private let engine: RemoteEngine

    init() {
        var timing = RemoteLink.Timing()
        timing.retry = { _ in .milliseconds(1) }
        // None of the link's own: on a slow machine one comes between the engine's, and after more a quiet PC is
        // taken for gone
        timing.ping = .seconds(3600)
        engine = RemoteEngine(link: RemoteLink(wayIn: wayIn, timing: timing))
        engine.frontend = frontend
    }

    /// Once all the PC has said is told
    private func settled(_ channel: FakePCChannel, _ mark: String) async throws {
        channel.say(#"{"t":"status","key":"mark","value":"\#(mark)"}"#)
        while frontend.statuses["mark"] != mark { try await Task.sleep(for: .milliseconds(1)) }
    }

    /// The next ping of the engine's own: the link's, which only keep the channel, are all 0
    private func asked(_ channel: FakePCChannel) async throws -> Int? {
        while true {
            let id = try await channel.heard(pings: true)["id"] as? Int
            if id != 0 { return id }
        }
    }

    private func attached(_ instance: String = "pc-1") async throws -> FakePCChannel {
        let channel = try await wayIn.next()
        channel.hello(instance)
        _ = try await channel.heard()
        return channel
    }

    @Test func whatThePCSendsReachesTheFrontend() async throws {
        var notices: [RemoteEngine.Notice] = []
        engine.onNotice = { notices.append($0) }
        engine.link.start()
        defer { engine.link.stop() }
        let pc = try await attached()
        pc.say(#"{"t":"clear"}"#)
        pc.say(#"{"t":"gap","skipped":4}"#)
        pc.say(#"{"t":"line","seq":5,"text":"Hello","runs":[[0,5,7]],"prompt":true,"time":9,"replay":true}"#)
        pc.say(#"{"t":"lineUpdated","seq":5,"text":"Hullo","runs":[[0,1,2]],"prompt":true}"#)
        pc.say(#"{"t":"lineUpdated","seq":5,"deleted":true}"#)
        pc.say(#"{"t":"tail","text":"Name? ","runs":[],"prompt":true,"time":7}"#)
        pc.say(#"{"t":"status","key":"connection","value":"connected"}"#)
        pc.say(#"{"t":"status","key":"sendError","value":"the game is not asking for hidden input"}"#)
        pc.say(#"{"t":"error","message":"send: no profile is open"}"#)
        pc.say(#"{"t":"hiddenInput","wanted":true}"#)
        try await settled(pc, "a")
        #expect(
            frontend.events == [
                .cleared,
                .line(text: "Hello", runs: [ColorRun(start: 0, length: 5, fg: 7)], isPrompt: true, time: 9, lineId: 5),
                .lineUpdated(lineId: 5, text: "Hullo", runs: [ColorRun(start: 0, length: 1, fg: 2)], isPrompt: true, deleted: false),
                .lineUpdated(lineId: 5, text: "", runs: [], isPrompt: false, deleted: true),
                .tail(text: "Name? ", runs: [], isPrompt: true, time: 7), .status(key: "connection", value: "connected"),
                .hiddenInput(true), .status(key: "mark", value: "a"),
            ])
        #expect(
            notices == [
                .linesMissed(4), .refused("the game is not asking for hidden input"), .refused("send: no profile is open"),
            ])
    }

    @Test func whatThePlayerDoesReachesThePC() async throws {
        engine.link.start()
        defer { engine.link.stop() }
        let pc = try await attached()
        pc.say(#"{"t":"synced","seq":0}"#)
        try await settled(pc, "a")
        engine.send("look")
        engine.sendHidden("hunter2")
        engine.dismissHidden()
        engine.connectTo(host: "elsewhere.example", port: 23, tls: true)
        engine.disconnectFromGame()
        #expect(try await pc.heard() == ["t": "send", "text": "look"])
        #expect(try await pc.heard() == ["t": "sendHidden", "text": "hunter2"])
        #expect(try await pc.heard() == ["t": "dismissHidden"])
        #expect(try await pc.heard() == ["t": "connect"], "the PC's own profile has the address")
        #expect(try await pc.heard() == ["t": "disconnect"])
    }

    // However long either takes: the PC says how the game's connection stands before it answers
    @Test func aGameNewInFrontIsSoUntilThePCAnswers() async throws {
        engine.link.start()
        defer { engine.link.stop() }
        let pc = try await attached()
        try await settled(pc, "a")
        #expect(!engine.frontJustChanged)
        pc.say(#"{"t":"status","key":"profile","value":"One closed"}"#)
        pc.say(#"{"t":"status","key":"profile","value":"Two loaded"}"#)
        #expect(try await asked(pc) == 1)
        #expect(try await asked(pc) == 2)
        pc.say(#"{"t":"pong","id":1}"#)
        try await settled(pc, "b")
        #expect(engine.frontJustChanged, "that answers for the one before")
        pc.say(#"{"t":"pong","id":2}"#)
        try await settled(pc, "c")
        #expect(!engine.frontJustChanged)
        pc.say(#"{"t":"status","key":"profile","value":"Two loaded"}"#)
        try await settled(pc, "d")
        #expect(!engine.frontJustChanged)
        pc.say(#"{"t":"status","key":"profile","value":"One loaded"}"#)
        try await settled(pc, "e")
        #expect(engine.frontJustChanged)
        // The next channel says how the connection stands, and then that this is all
        pc.close()
        let next = try await attached()
        try await settled(next, "f")
        #expect(engine.frontJustChanged)
        next.say(#"{"t":"synced","seq":0}"#)
        try await settled(next, "g")
        #expect(!engine.frontJustChanged)
    }

    @Test func whatIsSentWithNoChannelIsSaidToGoNowhere() async throws {
        var notices: [RemoteEngine.Notice] = []
        engine.onNotice = { notices.append($0) }
        engine.send("look")
        engine.link.start()
        defer { engine.link.stop() }
        engine.sendHidden("hunter2")
        #expect(notices == [.notConnected, .notConnected])
    }

    /// A script's change to a line of the new run must not reach an old one still on screen
    @Test func aLaterRunsLinesHaveNumbersOfTheirOwn() async throws {
        var notices: [RemoteEngine.Notice] = []
        engine.onNotice = { notices.append($0) }
        engine.link.start()
        defer { engine.link.stop() }
        let pc = try await attached()
        for seq in 1...3 { pc.line(seq) }
        try await settled(pc, "a")
        pc.close()
        let same = try await attached()
        same.line(4)
        try await settled(same, "b")
        #expect(notices == [])
        same.close()
        let restarted = try await attached("pc-2")
        restarted.line(1)
        restarted.say(#"{"t":"lineUpdated","seq":1,"deleted":true}"#)
        try await settled(restarted, "c")
        let numbers = frontend.events.compactMap { if case .line(_, _, _, _, let id) = $0 { id } else { nil } }
        #expect(numbers == [1, 2, 3, 4, 5])
        #expect(frontend.events.contains(.lineUpdated(lineId: 5, text: "", runs: [], isPrompt: false, deleted: true)))
        #expect(notices == [.newRun])
    }

    /// As when the player goes to a password manager and back: what is typed next is still the password
    @Test func aMaskedLineStaysMaskedUntilThePCSaysOtherwise() async throws {
        engine.link.start()
        defer { engine.link.stop() }
        let pc = try await attached()
        pc.say(#"{"t":"hiddenInput","wanted":true}"#)
        try await settled(pc, "a")
        pc.close()
        let again = try await attached()
        try await settled(again, "b")
        engine.link.stop()
        engine.link.start()
        let back = try await attached()
        try await settled(back, "c")
        #expect(frontend.events.filter { if case .hiddenInput = $0 { true } else { false } } == [.hiddenInput(true)])
        back.say(#"{"t":"hiddenInput","wanted":false}"#)
        try await settled(back, "d")
        #expect(frontend.events.contains(.hiddenInput(false)))
    }

    /// Until then its lines are old, its statuses may be the last channel's, and the game may have asked for a password
    /// while this device was away, which the PC says only after the lines missed
    @Test func aCommandWaitsUntilAllMissedHasCome() async throws {
        var notices: [RemoteEngine.Notice] = []
        var told: [Bool] = []
        engine.onNotice = { notices.append($0) }
        engine.onCaughtUp = { [engine] in told.append(engine.isCaughtUp) }
        engine.link.start()
        defer { engine.link.stop() }
        for time in 1...2 {
            let pc = try await attached()
            pc.line(time)
            pc.say(#"{"t":"hiddenInput","wanted":false}"#)
            try await settled(pc, "early \(time)")
            #expect(!engine.isCaughtUp)
            #expect(told.count == time - 1)
            engine.send("hunter2")
            // Another game may be in front there now, at its own password
            engine.sendHidden("hunter2")
            engine.dismissHidden()
            engine.disconnectFromGame()
            engine.connectTo(host: "", port: 0, tls: nil)
            pc.say(##"{"t":"synced","seq":\##(time)}"##)
            try await settled(pc, "late \(time)")
            #expect(engine.isCaughtUp)
            #expect(told.count == time)
            engine.send("look")
            #expect(try await pc.heard() == ["t": "send", "text": "look"])
            pc.close()
        }
        #expect(notices == Array(repeating: .notConnected, count: 10))
        #expect(told == [true, true])
        let last = try await attached()
        last.say(#"{"t":"synced","seq":2}"#)
        try await settled(last, "last")
        engine.link.stop()
        #expect(!engine.isCaughtUp)
    }

    /// Where the channel is slow, Mudlet says synced with the last of a long scrollback still to come, and whether the
    /// game hides input only after it
    @Test func aLongScrollbackHasComeOnlyWithItsLastLine() async throws {
        engine.link.start()
        defer { engine.link.stop() }
        let pc = try await attached()
        pc.line(1)
        pc.say(#"{"t":"synced","seq":4}"#)
        try await settled(pc, "a")
        #expect(!engine.isCaughtUp)
        #expect(try await pc.heard(pings: true) == ["t": "ping", "id": 1])
        // The link's own ping, sent before
        pc.say(#"{"t":"pong","id":0}"#)
        try await settled(pc, "b")
        #expect(!engine.isCaughtUp)
        pc.line(2)
        pc.say(#"{"t":"pong","id":1}"#)
        try await settled(pc, "c")
        #expect(!engine.isCaughtUp, "it had more to send, and may again")
        #expect(try await pc.heard(pings: true) == ["t": "ping", "id": 2])
        pc.line(3)
        try await settled(pc, "d")
        #expect(!engine.isCaughtUp)
        pc.line(4)
        try await settled(pc, "e")
        #expect(engine.isCaughtUp)
    }

    /// Lines a script deleted before they were sent never come
    @Test func aScrollbackWhoseLastLinesWereDeletedHasComeToo() async throws {
        var told = 0
        engine.onCaughtUp = { told += 1 }
        engine.link.start()
        defer { engine.link.stop() }
        let pc = try await attached()
        pc.line(1)
        pc.say(#"{"t":"synced","seq":4}"#)
        #expect(try await pc.heard(pings: true) == ["t": "ping", "id": 1])
        pc.say(#"{"t":"pong","id":1}"#)
        try await settled(pc, "a")
        #expect(engine.isCaughtUp)
        pc.line(5)
        try await settled(pc, "b")
        #expect(told == 1)
    }

    private func tails() -> [String] {
        frontend.events.compactMap { if case .tail(let text, _, _, _) = $0 { text } else { nil } }
    }

    /// The PC sends the line being written only as it changes, and a frontend drops it at each finished one
    @Test func aPromptWrittenAgainAsItWasIsShownAgain() async throws {
        engine.link.start()
        defer { engine.link.stop() }
        let pc = try await attached()
        pc.say(#"{"t":"tail","text":"> ","runs":[[0,1,2]],"prompt":true,"time":7}"#)
        pc.line(1, "> look")
        pc.line(2, "A room")
        while tails().count < 2 { try await Task.sleep(for: .milliseconds(1)) }
        #expect(
            frontend.events.last
                == .tail(text: "> ", runs: [ColorRun(start: 0, length: 1, fg: 2)], isPrompt: true, time: 7))
        try await Task.sleep(for: RemoteEngine.tailWait * 2)
        #expect(tails() == ["> ", "> "], "once, after the last of the lines")
    }

    /// Shown at each line, the prompt just answered would flash below the answer
    @Test func aPromptThatChangedOrWentIsNotShownAgain() async throws {
        engine.link.start()
        let pc = try await attached()
        func prompt(_ text: String) { pc.say(#"{"t":"tail","text":"\#(text)","runs":[],"prompt":true,"time":7}"#) }
        prompt("100> ")
        pc.line(1, "100> look")
        prompt("99> ")
        try await settled(pc, "a")
        try await Task.sleep(for: RemoteEngine.tailWait * 2)
        #expect(tails() == ["100> ", "99> "])
        // Emptied, the PC has none, and says nothing of that
        pc.say(#"{"t":"clear"}"#)
        pc.line(2)
        prompt("98> ")
        pc.line(3)
        try await settled(pc, "b")
        pc.close()
        let again = try await attached()
        again.line(4)
        try await settled(again, "c")
        try await Task.sleep(for: RemoteEngine.tailWait * 2)
        #expect(tails() == ["100> ", "99> ", "98> "], "nor the last channel's on this one")
        again.say(#"{"t":"tail","text":"97> ","runs":[],"prompt":true,"time":7}"#)
        again.line(5)
        try await settled(again, "d")
        engine.link.stop()
        try await Task.sleep(for: RemoteEngine.tailWait * 2)
        #expect(tails() == ["100> ", "99> ", "98> ", "97> "], "nor once stopped")
    }

    /// Mudlet there may have no profile open now, and says nothing of what it has not. The connection it always says,
    /// and a made-up end of it would read as the game's drop
    @Test func aLaterRunLeavesNoStatusOfTheOneBefore() async throws {
        var notices: [RemoteEngine.Notice] = []
        engine.onNotice = { [frontend] in
            notices.append($0)
            #expect(frontend.statuses["profile"] == "", "told last, so that a stop from it is the end")
            #expect(frontend.statuses["mark"] == "", "and before anything of the new run")
        }
        engine.link.start()
        defer { engine.link.stop() }
        let pc = try await attached()
        pc.say(#"{"t":"status","key":"profile","value":"Foo loaded"}"#)
        pc.say(#"{"t":"status","key":"connection","value":"connected"}"#)
        try await settled(pc, "a")
        pc.close()
        let same = try await attached()
        try await settled(same, "b")
        #expect(frontend.statuses["profile"] == "Foo loaded")
        same.close()
        let restarted = try await attached("pc-2")
        restarted.say(#"{"t":"status","key":"scrollback","value":"2000"}"#)
        try await settled(restarted, "c")
        #expect(frontend.statuses == ["profile": "", "connection": "connected", "scrollback": "2000", "mark": "c"])
        #expect(notices == [.newRun], "though the run before had no lines")
    }

    @Test func aStopFromALineIsTheLastThingTold() async throws {
        var told = 0
        engine.onCaughtUp = { told += 1 }
        engine.link.start()
        let pc = try await attached()
        pc.say(#"{"t":"tail","text":"> ","runs":[],"prompt":true,"time":7}"#)
        pc.say(#"{"t":"synced","seq":1}"#)
        try await settled(pc, "a")
        frontend.onLine = { [engine] in engine.link.stop() }
        pc.line(1)
        while engine.link.state != .stopped { try await Task.sleep(for: .milliseconds(1)) }
        try await Task.sleep(for: .milliseconds(20))
        #expect(frontend.events.last == .line(text: "line 1", runs: [], isPrompt: false, time: 0, lineId: 1))
        #expect(told == 0)
    }

    @Test func whatThePCDoesNotServeIsRefused() {
        #expect(throws: EngineRefusal.self) { try engine.packages() }
        #expect(throws: EngineRefusal.self) { try engine.setAppMapSize(Size(width: 1, height: 1), scale: 1) }
        #expect(engine.windowText("main", first: 0, count: 1) == nil)
        #expect(!engine.runLua("echo('x')"))
        #expect(engine.complete("lo", fromHistory: false) == "")
        #expect(engine.history() == [])
    }
}
