import Foundation
import MudletCore
import Observation
import Testing

// The pairing kept and the game there started and stopped, as Android's RemotePlay
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RemotePlayTests {
    private let secrets = MemorySecrets()
    private let wayIn = FakeWayIn()

    private func play() -> RemotePlay {
        var timing = RemoteLink.Timing()
        timing.retry = { _ in .seconds(3600) }
        return RemotePlay(passwords: PasswordStore(items: secrets), timing: timing) { [wayIn] _ in wayIn }
    }

    private func pairing(_ id: Character = "B") throws -> RemotePairing {
        let fingerprint = Array(repeating: "AB", count: 32).joined(separator: ":")
        let json = #"{"s":"wss://intro.example.org/ws","id":"\#(String(repeating: id, count: 22))","fp":"\#(fingerprint)","k":"\#(String(repeating: "A", count: 43))"}"#
        return try #require(RemotePairing(json: json))
    }

    private func until(_ holds: () -> Bool) async throws {
        while !holds() { try await Task.sleep(for: .milliseconds(1)) }
    }

    /// Attached, with all missed had
    private func attached(_ play: RemotePlay) async throws -> FakePCChannel {
        let pc = try await wayIn.next()
        pc.hello()
        pc.say(#"{"t":"synced","seq":0}"#)
        try await until { play.isCaughtUp }
        return pc
    }

    @Test func thePairingIsKeptWithThePasswordsUntilForgotten() throws {
        let (play, paired) = (play(), try pairing())
        #expect(play.pairing == nil)
        #expect(play.pair(with: paired))
        #expect(secrets.items == ["remote:pc": paired.json])
        let next = self.play()
        next.read()
        #expect(next.pairing == paired)
        #expect(play.forget())
        #expect(play.pairing == nil)
        #expect(secrets.items.isEmpty)
    }

    @Test func whatTheKeychainRefusesChangesNothing() async throws {
        let (play, paired) = (play(), try pairing())
        #expect(play.pair(with: paired))
        play.start(for: 1)
        defer { play.stop(for: 1) }
        _ = try await attached(play)
        secrets.failing = SecretItemsError(status: -1)
        #expect(!play.pair(with: try pairing("C")))
        #expect(!play.forget())
        #expect(play.pairing == paired)
        #expect(play.state == .attached)
    }

    @Test func aPairingTheKeychainCouldNotReadIsReadAgainAndPlayedOnAnOpenScreen() async throws {
        #expect(play().pair(with: try pairing()))
        secrets.failing = SecretItemsError(status: -1)
        let play = play()
        play.start(for: 1)
        defer { play.stop(for: 1) }
        play.read()
        #expect(play.pairing == nil)
        #expect(play.unread == .keychain(SecretItemsError(status: -1)))
        secrets.failing = nil
        play.read()
        #expect(play.pairing == (try pairing()))
        #expect(play.unread == nil)
        _ = try await attached(play)
        // Read again on an open game, nothing changes
        play.read()
        #expect(play.state == .attached)
    }

    @Test func whatIsKeptButIsNoPairingIsSaidAndForgotten() throws {
        try secrets.setSecret("{}", for: "remote:pc")
        let play = play()
        play.read()
        #expect(play.pairing == nil)
        #expect(play.unread == .unusable)
        #expect(play.forget())
        #expect(play.unread == nil)
        #expect(secrets.items.isEmpty)
    }

    @Test func nothingIsReadBeforeTheAppAsks() throws {
        #expect(play().pair(with: try pairing()))
        #expect(play().pairing == nil)
    }

    @Test func theChannelIsOpenWhileAnyScreenShowsTheGame() async throws {
        let play = play()
        #expect(play.pair(with: try pairing()))
        #expect(play.engine == nil)
        play.start(for: 1)
        play.start(for: 2)
        play.start(for: 2)
        let pc = try await attached(play)
        let engine = play.engine
        play.stop(for: 2)
        play.stop(for: 2)
        #expect(play.state == .attached)
        play.stop(for: 1)
        #expect(!pc.isOpen)
        #expect(play.state == .stopped)
        #expect(!play.isCaughtUp)
        // The same game, with the lines it has
        play.start(for: 3)
        defer { play.stop(for: 3) }
        _ = try await attached(play)
        #expect(play.engine === engine)
    }

    @Test func aScreenFollowsTheChannel() async throws {
        let play = play()
        #expect(play.pair(with: try pairing()))
        play.start(for: 1)
        defer { play.stop(for: 1) }
        let (changes, changed) = AsyncStream.makeStream(of: Void.self)
        // As a view, which looks again only at a change it is told of
        func look() {
            withObservationTracking {
                _ = (play.state, play.isCaughtUp)
            } onChange: {
                changed.yield()
            }
        }
        var next = changes.makeAsyncIterator()
        look()
        let pc = try await wayIn.next()
        pc.hello()
        await next.next()
        try await until { play.state == .attached }
        look()
        pc.say(#"{"t":"synced","seq":0}"#)
        await next.next()
        try await until { play.isCaughtUp }
    }

    @Test func pairingOnAnOpenScreenPlaysThere() async throws {
        let play = play()
        play.start(for: 1)
        defer { play.stop(for: 1) }
        #expect(play.state == .stopped)
        #expect(play.pair(with: try pairing()))
        let first = try await attached(play)
        let engine = play.engine
        #expect(play.pair(with: try pairing("C")))
        #expect(!first.isOpen)
        #expect(!play.isCaughtUp)
        #expect(play.engine !== engine)
        _ = try await attached(play)
    }

    @Test func eachPairingIsPlayedWithItsOwnPC() async throws {
        var asked: [RemotePairing] = []
        let play = RemotePlay(passwords: PasswordStore(items: secrets)) { [wayIn] pairing in
            asked.append(pairing)
            return wayIn
        }
        play.start(for: 1)
        defer { play.stop(for: 1) }
        #expect(play.pair(with: try pairing()))
        #expect(play.pair(with: try pairing("C")))
        #expect(asked == [try pairing(), try pairing("C")])
        #expect(play.pairing == (try pairing("C")))
    }

    @Test func aChannelThatDropsIsNotCaughtUp() async throws {
        let play = play()
        #expect(play.pair(with: try pairing()))
        play.start(for: 1)
        defer { play.stop(for: 1) }
        let pc = try await attached(play)
        pc.close()
        try await until { play.state != .attached }
        #expect(!play.isCaughtUp)
    }

    @Test func aFailureStaysToldAsMoreScreensShowUntilThePCIsForgotten() async throws {
        let play = play()
        #expect(play.pair(with: try pairing()))
        wayIn.failNext(with: .noAnswer)
        play.start(for: 1)
        try await until { play.hasFailed }
        play.start(for: 1)
        #expect(play.hasFailed)
        play.start(for: 2)
        #expect(play.hasFailed)
        #expect(play.forget())
        #expect(!play.hasFailed)
    }

    @Test func forgettingEndsTheGame() async throws {
        let play = play()
        #expect(play.pair(with: try pairing()))
        play.start(for: 1)
        let pc = try await attached(play)
        #expect(play.forget())
        #expect(!pc.isOpen)
        #expect(play.engine == nil)
        #expect(play.state == .stopped)
    }

    @Test func aFailureIsToldThroughTheAttemptsAfterItUntilThePCAnswers() async throws {
        let play = play()
        #expect(play.pair(with: try pairing()))
        var failures: [RemoteFailure] = []
        play.onFailure = { failures.append($0) }
        wayIn.failNext(with: .noAnswer)
        play.start(for: 1)
        try await until { play.hasFailed }
        #expect(play.state == .connecting(after: .noAnswer))
        #expect(failures == [.noAnswer])
        play.retry()
        #expect(play.state == .connecting(after: nil))
        #expect(play.hasFailed)
        _ = try await attached(play)
        #expect(!play.hasFailed)
        play.stop(for: 1)
        // One screen's failure is not the next one's news
        wayIn.failNext(with: .noAnswer)
        play.start(for: 1)
        try await until { play.hasFailed }
        play.stop(for: 1)
        play.start(for: 1)
        defer { play.stop(for: 1) }
        #expect(!play.hasFailed)
    }
}
