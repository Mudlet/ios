// Empty but in builds with remote play, as is the whole package: docs/release.md, "Export compliance"
#if REMOTE_PLAY
    internal import CDataChannel
    import Foundation
    import MudletCore
    import Synchronization

    #if canImport(os)
        import os
    #endif

    /// This device's end of a WebRTC connection with one data channel, which it opens: libdatachannel's, over its C
    /// interface. Its connection lasts until `close()`, which every one made must get, though nothing else holds it.
    final class RtcPeer: RemoteChannel {
        /// What happens on the way to an open channel
        enum Event: Sendable {
            /// The offer can be taken: this device's addresses are in it, or those found by when the time for it was up
            case gathered
            /// A path to the other end was found, before any encryption
            case reached
            case open
            /// The channel or the whole connection has ended
            case closed
        }

        // Desktop Mudlet takes the first data channel, whatever its name; this is Android's
        private static let label = "mudlet"

        let events: AsyncStream<Event>
        let messages: AsyncStream<String>
        private let event: AsyncStream<Event>.Continuation
        private let message: AsyncStream<String>.Continuation
        private let connection: Int32
        private let channel: Int32
        private let closed = Atomic(false)
        private let over = Atomic(false)

        /// Starts to gather this device's addresses, asking one of the STUN servers, picked at random, how the
        /// internet sees it. Throws `RemoteFailure`.
        init(stunServers: [String]) throws {
            _ = Self.logging
            (events, event) = AsyncStream.makeStream()
            (messages, message) = AsyncStream.makeStream()
            connection = Self.withCStrings(stunServers) { servers in
                var config = rtcConfiguration()
                config.iceServers = servers.baseAddress
                config.iceServersCount = Int32(servers.count)
                // Else making the channel starts to gather, before the callbacks are there to be told
                config.disableAutoNegotiation = true
                return rtcCreatePeerConnection(&config)
            }
            guard connection >= 0 else { throw RemoteFailure.failed("no peer connection could be made") }
            channel = rtcCreateDataChannel(connection, Self.label)
            guard channel >= 0 else {
                rtcDeletePeerConnection(connection)
                throw RemoteFailure.failed("no data channel could be made")
            }

            Self.open.withLock {
                $0[connection] = self
                $0[channel] = self
            }
            rtcSetGatheringStateChangeCallback(connection) { id, state, _ in
                if state == RTC_GATHERING_COMPLETE { RtcPeer.of(id)?.event.yield(.gathered) }
            }
            rtcSetIceStateChangeCallback(connection) { id, state, _ in
                if state == RTC_ICE_CONNECTED { RtcPeer.of(id)?.event.yield(.reached) }
            }
            rtcSetStateChangeCallback(connection) { id, state, _ in
                if state == RTC_FAILED || state == RTC_CLOSED { RtcPeer.of(id)?.ended() }
            }
            rtcSetOpenCallback(channel) { id, _ in RtcPeer.of(id)?.event.yield(.open) }
            rtcSetClosedCallback(channel) { id, _ in RtcPeer.of(id)?.ended() }
            rtcSetMessageCallback(channel) { id, bytes, size, _ in
                // A text's size is negative, and counts the 0 after it. Mudlet sends nothing else
                guard let bytes, size < 0 else { return }
                let text = UnsafeRawBufferPointer(start: bytes, count: Int(-size) - 1)
                RtcPeer.of(id)?.message.yield(String(decoding: text, as: UTF8.self))
            }
            guard rtcSetLocalDescription(connection, "offer") >= 0 else {
                close()
                throw RemoteFailure.failed("no offer could be made")
            }
        }

        /// The offer, with the addresses gathered so far; nil if there is none.
        var offer: String? {
            let size = rtcGetLocalDescription(connection, nil, 0)
            guard size > 0 else { return nil }
            // More than it takes now, as an address may join it in between
            var text = [CChar](repeating: 0, count: Int(size) + 4096)
            guard rtcGetLocalDescription(connection, &text, Int32(text.count)) > 0 else { return nil }
            return text.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        }

        /// Has the offer taken with what is gathered so far, by the one waiting for `gathered`.
        func gatheredEnough() { event.yield(.gathered) }

        /// Takes the other end's answer. The connection then opens only with a certificate of the answer's fingerprint.
        func take(answer: String) throws {
            guard rtcSetRemoteDescription(connection, answer, "answer") >= 0 else {
                throw RemoteFailure.failed("the PC's answer could not be used")
            }
        }

        func send(_ text: String) -> Bool {
            // A negative size is a text's, which ends at its 0: JSON has none in it
            !over.load(ordering: .acquiring) && rtcSendMessage(channel, text, -1) >= 0
        }

        func close() {
            guard !closed.exchange(true, ordering: .acquiringAndReleasing) else { return }
            ended()
            Self.open.withLock {
                $0[connection] = nil
                $0[channel] = nil
            }
            // Not on this thread, which may be the main one or libdatachannel's own: letting a connection go waits for
            // what libdatachannel is in the middle of telling of it
            DispatchQueue.global().async { [connection, channel] in
                rtcDeleteDataChannel(channel)
                rtcDeletePeerConnection(connection)
            }
        }

        func ended() {
            // First, as the connection's end is told before libdatachannel has the channel refuse what is sent
            over.store(true, ordering: .releasing)
            event.yield(.closed)
            event.finish()
            message.finish()
        }

        // Why a call failed is only in libdatachannel's log
        private static let logging: Void = rtcInitLogger(RTC_LOG_WARNING) { _, message in
            guard let message else { return }
            let text = String(cString: message)
            #if canImport(os)
                // Private by default: it may name an address
                Logger(subsystem: "org.mudlet.mudlet", category: "rtc").warning("\(text)")
            #else
                FileHandle.standardError.write(Data("rtc: \(text)\n".utf8))
            #endif
        }

        // libdatachannel tells of things on threads of its own, naming what they are of by a number it never uses again: so
        // what it tells of a peer already closed finds none here, where a pointer to it would be to freed memory
        private static let open = Mutex<[Int32: RtcPeer]>([:])

        private static func of(_ id: Int32) -> RtcPeer? { open.withLock { $0[id] } }

        private static func withCStrings<R>(
            _ strings: [String], _ body: (UnsafeMutableBufferPointer<UnsafePointer<CChar>?>) -> R
        ) -> R {
            let copies = strings.map { strdup($0) }
            defer { copies.forEach { free($0) } }
            var pointers = copies.map { UnsafePointer($0) }
            return pointers.withUnsafeMutableBufferPointer { body($0) }
        }
    }
#endif
