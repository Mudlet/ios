import MudletCore
import MudletCoreTesting
import Testing

/// The developers' self-test, against the fake engine: it connects a profile of its own, shows what the game sends,
/// sends commands and Lua, and lists the engine's statuses
@MainActor
struct SelfTestTests {
    let host = RecordingEngineHost()
    let selfTest = SelfTest()

    // What the app's IFrontend passes on to the self-test for its profile
    private func passOn(_ frontend: RecordingFrontend) {
        for event in frontend.events {
            switch event {
            case let .line(text, _, _, _, _): selfTest.line(text)
            case let .tail(text, _, _, _): selfTest.tail(text)
            case .cleared: selfTest.cleared()
            case let .status(key, value): selfTest.status(key, value: value)
            default: break
            }
        }
        frontend.removeAll()
    }

    @Test func connectsAProfileOfItsOwnAndShowsWhatTheGameSends() throws {
        let control = FakeEngineControl(host: host, profiles: [Profile(name: "Dark Realm", host: "realm.example.org")])
        #expect(try selfTest.connect(control, host: " fake.example.org ", port: "4000", tls: true))
        let profile = try #require(control.profiles().first)
        #expect(profile == Profile(name: SelfTest.profile, host: "fake.example.org", port: 4000, tls: true))
        #expect(control.session(SelfTest.profile)?.calls.contains("connectTo(fake.example.org:4000)") == true)
        #expect(control.session("Dark Realm") == nil)
        passOn(try #require(host.frontends[SelfTest.profile]))
        #expect(selfTest.lines.first == "Welcome to Fake MUD!")
        #expect(selfTest.statusLines.contains("connection: connected"))
    }

    @Test func connectingAgainReconnectsWithWhatWasTyped_andAPortThatIsNoNumberIsTelnets() throws {
        let control = FakeEngineControl(host: host)
        #expect(try selfTest.connect(control, host: "a.example.org", port: "23", tls: false))
        #expect(try selfTest.connect(control, host: "b.example.org", port: "telnet", tls: false))
        #expect(control.profiles() == [Profile(name: SelfTest.profile, host: "b.example.org", port: 23)])
        #expect(control.session(SelfTest.profile)?.calls.contains("connectTo(b.example.org:23)") == true)
        #expect(try !selfTest.connect(control, host: " ", port: "23", tls: false), "no host, nothing done")
        #expect(control.session(SelfTest.profile)?.calls.filter { $0.hasPrefix("connectTo") }.count == 1)
    }

    @Test func aPlayersOwnProfileSpeltOtherwiseOrWithALoginIsNeverOverwritten() throws {
        let players = Profile(name: "self-test", host: "realm.example.org", login: "Heroine", autoReconnect: true)
        let control = FakeEngineControl(host: host, profiles: [players])
        #expect(throws: EngineRefusal.self) {
            try selfTest.connect(control, host: "fake.example.org", port: "23", tls: false)
        }
        #expect(control.profiles() == [players])
        let spelt = Profile(name: "SELF-TEST", host: "realm.example.org", port: 4000)
        let other = FakeEngineControl(host: host, profiles: [spelt])
        #expect(throws: EngineRefusal.self) { try selfTest.connect(other, host: "fake.example.org", port: "23", tls: false) }
        #expect(other.profiles() == [spelt])
    }

    @Test func aPortOutsideWhatTcpHasIsTelnets() throws {
        for port in ["0", "-5", "65536", "99999"] {
            let control = FakeEngineControl(host: host)
            #expect(try selfTest.connect(control, host: "fake.example.org", port: port, tls: false))
            #expect(control.profiles().first?.port == SelfTest.telnetPort, "\(port)")
        }
    }

    @Test func aCommandGoesToTheGame_andLuaAfterLuaRuns() throws {
        let control = FakeEngineControl(host: host)
        _ = try selfTest.connect(control, host: "fake.example.org", port: "23", tls: false)
        let engine = try #require(control.session(SelfTest.profile))
        selfTest.submit("look", to: engine)
        selfTest.submit("lua echo('hi')", to: engine)
        selfTest.submit("lua", to: engine)
        #expect(engine.sent == ["look", "lua"])
        #expect(engine.luaRun == ["echo('hi')"])
    }

    @Test func keepsTheNewestLines_andATailUntilTheLineThatEndsIt() {
        for n in 1...(SelfTest.maxLines + 5) { selfTest.line("line \(n)") }
        #expect(selfTest.lines.count == SelfTest.maxLines)
        #expect(selfTest.lines.first == "line 6")
        #expect(selfTest.received == SelfTest.maxLines + 5, "still counting once the lines are full")
        selfTest.tail("HP: 10")
        #expect(selfTest.tail == "HP: 10")
        selfTest.line("HP: 10>")
        #expect(selfTest.tail == nil)
        #expect(selfTest.firstLine == 6, "the number of the oldest line kept, for the console to tell lines apart")
        selfTest.cleared()
        #expect(selfTest.lines.isEmpty)
    }

    @Test func listsTheEnginesStatusesAndItsProfilesInOrder() {
        selfTest.engineStatus("heartbeatTicks", value: "3")
        selfTest.status("connection", value: "connected")
        selfTest.engineStatus("fontFamily", value: "Menlo")
        selfTest.engineStatus("heartbeatTicks", value: "4")
        #expect(selfTest.statusLines == ["fontFamily: Menlo", "heartbeatTicks: 4", "connection: connected"])
    }

    @Test func theScreenIsTheCellsThatFit() {
        #expect(SelfTest.screenSize(width: 400, height: 300, cellWidth: 8, cellHeight: 15) == Size(width: 50, height: 20))
        #expect(SelfTest.screenSize(width: 2, height: 2, cellWidth: 8, cellHeight: 15) == Size(width: 1, height: 1))
        #expect(SelfTest.screenSize(width: 400, height: 300, cellWidth: 0, cellHeight: 15) == nil)
    }
}
