// Empty but in builds with remote play, as is the whole package: docs/release.md, "Export compliance"
#if REMOTE_PLAY
    import Foundation
    import MudletCore

    /// A WebSocket that carries text, to an introducing server.
    protocol TextSocket: Sendable {
        /// Once it is open; throws when it did not open, or has ended
        func send(_ text: String) async throws
        /// The next text, after `send`; throws when the socket has ended
        func receive() async throws -> String
        /// Ends a `send` or `receive` under way too, which cancelling its task need not; again does nothing
        func close()
    }

    /// The introducing server the pairing names (Mudlet/remote-play-introducer), which passes this device's offer to the PC
    /// and the PC's answer back, as Android's docs/protocol.md has it.
    public struct WebSocketIntroducer: RemoteIntroducer {
        private struct NotOpened: Error {}

        private let opening: Duration
        private let open: @Sendable (_ server: String) throws -> any TextSocket

        /// `opening` is how long the server may take to open the socket. How long the PC may then take to answer is
        /// `IntroducedWayIn`'s to say, so that its silence is not taken for the server's
        init(opening: Duration = .seconds(15), open: @escaping @Sendable (_ server: String) throws -> any TextSocket) {
            self.opening = opening
            self.open = open
        }

        private struct Offer: Encodable {
            let t = "offer"
            let id, sdp, mac: String
        }

        private struct Reply: Decodable {
            var t: String
            var sdp, reason: String?
        }

        public func answer(to offer: String, mac: String, from pairing: RemotePairing) async throws -> String {
            // Four strings, which JSONEncoder always writes
            let message = String(
                decoding: try! JSONEncoder().encode(Offer(id: pairing.id, sdp: offer, mac: mac)), as: UTF8.self)
            do {
                let socket = try open(pairing.server)
                defer { socket.close() }
                return try await withTaskCancellationHandler {
                    try await send(message, on: socket)
                    while true {
                        // What this device does not know is left, as on Android
                        if let answer = try Self.answer(in: try await socket.receive()) { return answer }
                    }
                } onCancel: {
                    socket.close()
                }
            } catch let failure as RemoteFailure {
                throw failure
            } catch {
                try Task.checkCancellation()
                throw RemoteFailure.noServer(String(describing: error))
            }
        }

        private func send(_ text: String, on socket: any TextSocket) async throws {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await socket.send(text) }
                group.addTask {
                    try await Task.sleep(for: opening)
                    socket.close()
                    throw NotOpened()
                }
                defer { group.cancelAll() }
                try await group.next()
            }
        }

        /// The PC's answer in what the server sent; nil for anything but an answer. Throws why there is none.
        static func answer(in text: String) throws -> String? {
            guard let reply = try? JSONDecoder().decode(Reply.self, from: Data(text.utf8)) else { return nil }
            switch reply.t {
            case "answer": return reply.sdp ?? ""
            case "error":
                switch reply.reason {
                case "pc-offline": throw RemoteFailure.noAnswer
                case "not-paired": throw RemoteFailure.notPaired
                case let reason: throw RemoteFailure.failed("the PC refused: \(reason ?? "no reason")")
                }
            default: return nil
            }
        }
    }

    #if canImport(Darwin)
        extension WebSocketIntroducer {
            /// Over the system's WebSocket, which trusts the authorities iOS does.
            public init() { self.init { try SystemSocket($0) } }
        }

        final class SystemSocket: TextSocket {
            private let session: URLSession
            private let task: URLSessionWebSocketTask

            init(_ server: String) throws {
                guard let url = URL(string: server) else { throw URLError(.badURL) }
                // Of its own, with no cookies or cache: the server is told nothing of an earlier time
                let configuration = URLSessionConfiguration.ephemeral
                // Without a word from the server, as while the PC thinks: longer than any wait for its answer
                configuration.timeoutIntervalForRequest = 120
                session = URLSession(configuration: configuration)
                task = session.webSocketTask(with: url)
                // The server takes no message over 64 thousand characters, so the PC's answer is none
                task.maximumMessageSize = 256 * 1024
                task.resume()
            }

            func send(_ text: String) async throws { try await task.send(.string(text)) }

            func receive() async throws -> String {
                while true {
                    if case .string(let text) = try await task.receive() { return text }
                }
            }

            func close() {
                task.cancel(with: .goingAway, reason: nil)
                // At once too: the close above may wait for a server that says nothing, and what is under way with it
                session.invalidateAndCancel()
            }
        }
    #endif
#endif
