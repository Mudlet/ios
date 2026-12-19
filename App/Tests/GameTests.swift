import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing

@testable import Mudlet

struct ConnectionTests {
    @Test func theStatusIsRead() {
        #expect(Connection(status: "connecting game.org:23") == .connecting(address: "game.org:23"))
        #expect(Connection(status: "connected") == .connected)
        #expect(Connection(status: "disconnected") == .disconnected)
        #expect(Connection(status: "error: host not found") == .error("host not found"))
    }

    @Test func theBannerFollowsTheConnection() {
        let connecting = Connection.connecting(address: "g:23")
        #expect(ConnectionBanner.after(.connected, .disconnected, shown: nil, playerDisconnected: false) == .dropped)
        #expect(ConnectionBanner.after(.connected, .disconnected, shown: nil, playerDisconnected: true) == nil)
        let failed = ConnectionBanner.after(connecting, .disconnected, shown: nil, playerDisconnected: false)
        #expect(failed == .failedToConnect)
        #expect(
            ConnectionBanner.after(connecting, .error("no"), shown: nil, playerDisconnected: false) == .error("no"))
        #expect(ConnectionBanner.after(.disconnected, connecting, shown: .dropped, playerDisconnected: false) == nil)
        #expect(
            ConnectionBanner.after(.error("no"), .disconnected, shown: .error("no"), playerDisconnected: false)
                == .error("no"))
    }
}

@MainActor
struct GameSessionTests {
    private func connectedGame() throws -> (AppEngine, GameSession) {
        let passwords = PasswordStore(items: MemorySecrets())
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = AppEngine(passwords: passwords, control: control)
        control.host = engine
        let game = try #require(try engine.connect("Fake"))
        return (engine, game)
    }

    @Test func theGameClosingTheConnectionIsADrop() throws {
        let (engine, game) = try connectedGame()
        game.engine.send("Ann")
        game.engine.sendHidden("secret")
        game.engine.send("quit")
        #expect(game.connection == .disconnected)
        #expect(game.banner == .dropped)

        game.reconnect(to: engine.profiles.first)
        #expect(game.banner == nil)
        #expect(game.connection == .connected)
    }

    @Test func thePlayersDisconnectShowsNoBanner() throws {
        let (_, game) = try connectedGame()
        game.disconnect()
        #expect(game.connection == .disconnected)
        #expect(game.banner == nil)
    }

    @Test func newTextIsAnnouncedOnceItStopsComing() async throws {
        let (_, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        game.engine.send("Ann")
        game.engine.sendHidden("secret")
        game.engine.send("look")
        try await Task.sleep(for: .milliseconds(400))
        #expect(said.count == 1)
        #expect(said.first?.contains("A fountain splashes here.") == true)
    }
}

struct InputLineKeyTests {
    // UIKit's arrow keys carry the number pad's flag, and with it alone they are still unmodified
    @Test func anArrowsNumberPadFlagIsNoModifier() {
        #expect(InputLine.unmodified([]))
        #expect(InputLine.unmodified(.numericPad))
        #expect(InputLine.unmodified([.numericPad, .capsLock]))
        #expect(!InputLine.unmodified([.numericPad, .command]))
        #expect(!InputLine.unmodified(.shift))
        #expect(!InputLine.unmodified(.option))
        #expect(!InputLine.unmodified(.control))
    }
}
