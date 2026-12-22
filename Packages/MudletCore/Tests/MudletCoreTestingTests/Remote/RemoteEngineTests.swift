import MudletCore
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
        engine = RemoteEngine(link: RemoteLink(wayIn: wayIn, timing: timing))
        engine.frontend = frontend
    }

    /// Once all the PC has said is told
    private func settled(_ channel: FakePCChannel, _ mark: String) async throws {
        channel.say(#"{"t":"status","key":"mark","value":"\#(mark)"}"#)
        while frontend.statuses["mark"] != mark { try await Task.sleep(for: .milliseconds(1)) }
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
                .hiddenInput(false), .cleared,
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

    @Test func aMaskedLineIsUnmaskedWhenTheChannelEnds() async throws {
        var states: [RemoteLink.State] = []
        engine.onState = { states.append($0) }
        engine.link.start()
        defer { engine.link.stop() }
        let pc = try await attached()
        pc.say(#"{"t":"hiddenInput","wanted":true}"#)
        try await settled(pc, "a")
        pc.close()
        _ = try await wayIn.next()
        #expect(frontend.events.last == .hiddenInput(false))
        #expect(states == [.connecting(after: nil), .attached, .connecting(after: .ended)])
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
