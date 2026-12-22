import CDataChannel
import Foundation
import Synchronization

@testable import MudletRtc

extension WebSocketIntroducer {
    /// The app's own on an iPhone; on Linux over libdatachannel's WebSocket, as Foundation's there needs a libcurl newer
    /// than Ubuntu's
    static var forTests: WebSocketIntroducer {
        #if canImport(Darwin)
            WebSocketIntroducer()
        #else
            WebSocketIntroducer { try RtcSocket($0) }
        #endif
    }
}

#if !canImport(Darwin)
    final class RtcSocket: TextSocket {
        struct Ended: Error {}

        // Nil for the socket's opening
        private static let told = Mutex<[Int32: AsyncStream<String?>.Continuation]>([:])
        private let events: AsyncStream<String?>
        private let id: Int32

        init(_ server: String) throws {
            id = rtcCreateWebSocket(server)
            guard id >= 0 else { throw Ended() }
            let (events, event) = AsyncStream.makeStream(of: String?.self)
            self.events = events
            Self.told.withLock { $0[id] = event }
            rtcSetMessageCallback(id) { id, bytes, size, _ in
                guard let bytes, size < 0 else { return }
                let text = String(cString: bytes)
                _ = RtcSocket.told.withLock { $0[id]?.yield(text) }
            }
            rtcSetClosedCallback(id) { id, _ in RtcSocket.told.withLock { $0[id]?.finish() } }
            rtcSetErrorCallback(id) { id, _, _ in RtcSocket.told.withLock { $0[id]?.finish() } }
            // Last, as it is told at once when the socket is open already
            rtcSetOpenCallback(id) { id, _ in _ = RtcSocket.told.withLock { $0[id]?.yield(nil) } }
        }

        func send(_ text: String) async throws {
            if !rtcIsOpen(id) {
                for await event in events where event == nil { break }
            }
            guard rtcSendMessage(id, text, -1) >= 0 else { throw Ended() }
        }

        func receive() async throws -> String {
            for await event in events { if let event { return event } }
            throw Ended()
        }

        func close() {
            guard let event = Self.told.withLock({ $0.removeValue(forKey: id) }) else { return }
            event.finish()
            DispatchQueue.global().async { [id] in rtcDeleteWebSocket(id) }
        }
    }
#endif
