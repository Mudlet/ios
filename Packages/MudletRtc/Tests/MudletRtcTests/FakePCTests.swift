#if os(Linux)
    import CDataChannel
    import Foundation
    import MudletCore
    import MudletRtc
    import Synchronization
    import Testing

    /// The whole way to a PC that does what desktop's does: Android's FakeRemotePc.cpp, a program of its own with the
    /// introducing server in it, and `RemoteLink` on the channel. On Linux, where a test can start it.
    @MainActor @Suite(.timeLimit(.minutes(1)))
    struct FakePCTests {
        private func link(to pc: FakePC) -> (RemoteLink, AsyncStream<RemoteMessage>) {
            var timing = RemoteLink.Timing()
            timing.retry = { _ in .milliseconds(200) }
            let link = RemoteLink(wayIn: IntroducedWayIn(pairing: pc.pairing, introducer: WebSocketIntroducer(), stunServers: []), timing: timing)
            let (messages, message) = AsyncStream.makeStream(of: RemoteMessage.self)
            link.onMessage = { told, _ in message.yield(told) }
            return (link, messages)
        }

        private func lines(_ messages: AsyncStream<RemoteMessage>, until last: String) async -> [String] {
            var lines: [String] = []
            for await case .line(_, let text, _, _, _, _) in messages {
                lines.append(text)
                if text == last { break }
            }
            return lines
        }

        @Test func aPairedPhonePlaysThroughThePC() async throws {
            let pc = try await FakePC()
            let (link, messages) = link(to: pc)
            link.start()
            defer { link.stop() }
            #expect(await lines(messages, until: "Welcome to the fake game.").count == 1)
            #expect(link.send(.send("say 🐉 Grüße")))
            await pc.said("SEND say 🐉 Grüße")
            #expect(await lines(messages, until: "You said: say 🐉 Grüße").count == 1)
        }

        @Test func aDroppedConnectionComesBackWithOnlyTheLinesMissed() async throws {
            let pc = try await FakePC()
            let (link, messages) = link(to: pc)
            link.start()
            defer { link.stop() }
            _ = await lines(messages, until: "Welcome to the fake game.")
            pc.tell("drop")
            await pc.said("DROPPED")
            pc.tell("line while away")
            await pc.said("HELLO same lastSeq=1")
            #expect(await lines(messages, until: "while away") == ["while away"])
        }

        @Test func aPhoneWithoutTheSecretIsRefused() async throws {
            let pc = try await FakePC()
            let wrong = try #require(RemotePairing(json: pc.pairing.json.replacing(#/"k":"[^"]*"/#, with: "\"k\":\"\(String(repeating: "A", count: 43))\"")))
            await #expect(throws: RemoteFailure.notPaired) {
                try await IntroducedWayIn(pairing: wrong, introducer: WebSocketIntroducer(), stunServers: []).open()
            }
            await pc.said("REFUSED not-paired")
        }

        @Test func aPCWithNoPathToItIsGivenUp() async throws {
            let pc = try await FakePC("--no-path")
            var timing = IntroducedWayIn.Timing()
            timing.open = .seconds(1)
            let start = ContinuousClock.now
            await #expect(throws: RemoteFailure.noAnswer) {
                try await IntroducedWayIn(pairing: pc.pairing, introducer: WebSocketIntroducer(), stunServers: [], timing: timing).open()
            }
            #expect(start.duration(to: .now) < .seconds(5))
        }
    }

    /// The program Scripts/build.sh builds beside the library.
    private final class FakePC: Sendable {
        let pairing: RemotePairing
        private let process: Mutex<Process>
        private let input: FileHandle
        private let output: AsyncStream<String>

        init(_ arguments: String...) async throws {
            let process = Process()
            process.executableURL = URL(filePath: #filePath).deletingLastPathComponent()
                .appending(path: "../../Built/linux/bin/fake-remote-pc").standardizedFileURL
            process.arguments = arguments
            let (input, output) = (Pipe(), Pipe())
            process.standardInput = input
            process.standardOutput = output
            try process.run()
            self.input = input.fileHandleForWriting
            let (lines, line) = AsyncStream.makeStream(of: String.self)
            let reading = output.fileHandleForReading
            Thread.detachNewThread {
                var rest = Data()
                while case let data = reading.availableData, !data.isEmpty {
                    rest += data
                    while let end = rest.firstIndex(of: 10) {
                        line.yield(String(decoding: rest[..<end], as: UTF8.self))
                        rest = Data(rest[(end + 1)...])
                    }
                }
                line.finish()
            }
            self.output = lines
            self.process = Mutex(process)
            var first = lines.makeAsyncIterator()
            let said = try #require(await first.next())
            pairing = try #require(RemotePairing(json: String(said.dropFirst("PAIRING ".count))))
        }

        deinit { process.withLock { $0.terminate() } }

        func tell(_ command: String) { input.write(Data((command + "\n").utf8)) }

        /// Waits until it says so, past what else it says.
        func said(_ line: String) async {
            for await said in output where said == line { return }
            Issue.record("the fake PC never said \(line)")
        }
    }

    /// The introducing server's side of the phone, over libdatachannel's own WebSocket, as Foundation's needs a libcurl
    /// newer than Ubuntu's.
    private struct WebSocketIntroducer: RemoteIntroducer {
        private static let sockets = Mutex<[Int32: AsyncStream<String?>.Continuation]>([:])

        private struct Message: Codable {
            var t: String
            var id, sdp, mac, reason: String?
        }

        func answer(to offer: String, mac: String, from pairing: RemotePairing) async throws -> String {
            let socket = rtcCreateWebSocket(pairing.server)
            try #require(socket >= 0)
            defer { rtcDeleteWebSocket(socket) }
            // Nil for the socket's opening
            let (events, event) = AsyncStream.makeStream(of: String?.self)
            Self.sockets.withLock { $0[socket] = event }
            defer { Self.sockets.withLock { $0[socket] = nil } }
            rtcSetMessageCallback(socket) { id, bytes, size, _ in
                guard let bytes, size < 0 else { return }
                let text = String(cString: bytes)
                _ = WebSocketIntroducer.sockets.withLock { $0[id]?.yield(text) }
            }
            rtcSetClosedCallback(socket) { id, _ in WebSocketIntroducer.sockets.withLock { $0[id]?.finish() } }
            // Last, as it is told at once when the socket is open already
            rtcSetOpenCallback(socket) { id, _ in _ = WebSocketIntroducer.sockets.withLock { $0[id]?.yield(nil) } }
            for await text in events {
                guard let text else {
                    let message = try JSONEncoder().encode(Message(t: "offer", id: pairing.id, sdp: offer, mac: mac))
                    rtcSendMessage(socket, String(decoding: message, as: UTF8.self), -1)
                    continue
                }
                let message = try JSONDecoder().decode(Message.self, from: Data(text.utf8))
                if let sdp = message.sdp { return sdp }
                throw message.reason == "not-paired" ? RemoteFailure.notPaired : .noAnswer
            }
            throw RemoteFailure.noAnswer
        }
    }
#endif
