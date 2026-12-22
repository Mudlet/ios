#if canImport(Darwin)
    import Foundation
    import MudletCore
    import Network
    import Testing

    @testable import MudletRtc

    /// The app's own WebSocket, to a server in the test's process
    @Suite(.timeLimit(.minutes(1)))
    struct SystemSocketTests {
        /// Answers each text it is sent with these messages, a binary one first; with none, ends the connection
        private static func server(_ replies: [String]) async throws -> (NWListener, String) {
            let parameters = NWParameters.tcp
            parameters.requiredInterfaceType = .loopback
            parameters.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { connection in
                connection.start(queue: .global())
                connection.receiveMessage { data, _, _, _ in
                    guard data != nil, !replies.isEmpty else { return connection.cancel() }
                    func send(_ data: Data, _ opcode: NWProtocolWebSocket.Opcode) {
                        let context = NWConnection.ContentContext(
                            identifier: "reply", metadata: [NWProtocolWebSocket.Metadata(opcode: opcode)])
                        connection.send(content: data, contentContext: context, completion: .idempotent)
                    }
                    send(Data([0, 255]), .binary)
                    for reply in replies { send(Data(reply.utf8), .text) }
                    // Holds the connection until this device ends it
                    connection.receiveMessage { _, _, _, _ in connection.cancel() }
                }
            }
            let (states, state) = AsyncStream.makeStream(of: NWListener.State.self)
            listener.stateUpdateHandler = { state.yield($0) }
            listener.start(queue: .global())
            for await now in states {
                if case .ready = now { break }
                if case .failed(let error) = now { throw error }
            }
            return (listener, "ws://127.0.0.1:\(try #require(listener.port).rawValue)/ws")
        }

        @Test func theAnswerComesOverTheSystemsWebSocket() async throws {
            let (listener, server) = try await Self.server([#"{"t":"pong"}"#, #"{"t":"answer","sdp":"v=0"}"#])
            defer { listener.cancel() }
            let answer = try await WebSocketIntroducer().answer(to: "o", mac: "m", from: LoopbackPC(server: server).pairing)
            #expect(answer == "v=0")
        }

        @Test func aServerThatHangsUpWasNotReached() async throws {
            let (listener, server) = try await Self.server([])
            defer { listener.cancel() }
            let failure = await #expect(throws: RemoteFailure.self) {
                try await WebSocketIntroducer().answer(to: "o", mac: "m", from: LoopbackPC(server: server).pairing)
            }
            guard case .noServer = failure else {
                Issue.record("\(String(describing: failure))")
                return
            }
        }

        // A listener that speaks no WebSocket: the socket never opens
        @Test func aServerThatNeverOpensTheSocketWasNotReached() async throws {
            let listener = try NWListener(using: .tcp)
            listener.newConnectionHandler = { connection in
                connection.start(queue: .global())
                connection.receiveMessage { _, _, _, _ in connection.cancel() }
            }
            let (ports, port) = AsyncStream.makeStream(of: UInt16.self)
            listener.stateUpdateHandler = { [weak listener] state in
                if case .ready = state, let ready = listener?.port { port.yield(ready.rawValue) }
            }
            listener.start(queue: .global())
            defer { listener.cancel() }
            var ready = ports.makeAsyncIterator()
            let number = try #require(await ready.next())
            let introducer = WebSocketIntroducer(opening: .seconds(1)) { try SystemSocket($0) }
            let failure = await #expect(throws: RemoteFailure.self) {
                try await introducer.answer(to: "o", mac: "m", from: LoopbackPC(server: "ws://127.0.0.1:\(number)/ws").pairing)
            }
            guard case .noServer = failure else {
                Issue.record("\(String(describing: failure))")
                return
            }
        }

        @Test func cancellingEndsTheWait() async throws {
            let (listener, server) = try await Self.server([#"{"t":"pong"}"#])
            defer { listener.cancel() }
            let pairing = try LoopbackPC(server: server).pairing
            let asking = Task { try await WebSocketIntroducer().answer(to: "o", mac: "m", from: pairing) }
            try await Task.sleep(for: .milliseconds(500))
            asking.cancel()
            await #expect(throws: CancellationError.self) { try await asking.value }
        }
    }
#endif
