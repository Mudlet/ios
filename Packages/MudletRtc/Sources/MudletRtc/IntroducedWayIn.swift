// Empty but in builds with remote play, as is the whole package: docs/release.md, "Export compliance"
#if REMOTE_PLAY
    import MudletCore

    /// How this device's offer reaches the paired PC, and the PC's answer this device. Neither says more than how to
    /// connect, and what introduces the two is trusted with nothing: the PC checks the offer's proof, and this device the
    /// answer's certificate.
    public protocol RemoteIntroducer: Sendable {
        /// The PC's answer to the offer, a session description as the offer is, with every address in it. `mac` is the
        /// offer's proof (`RemotePairing.proof(of:)`). Throws `RemoteFailure`, or ends soon once its task is cancelled.
        func answer(to offer: String, mac: String, from pairing: RemotePairing) async throws -> String
    }

    /// Opens a channel to the paired PC with an offer and an answer that something else carries between the two, as
    /// Android's `RemoteConnector` does. The channel itself is direct: there is no relay.
    public struct IntroducedWayIn: RemoteWayIn {
        public struct Timing: Sendable {
            /// How long this device looks for its own addresses: a STUN server may not answer, and the offer then goes without
            public var gather = Duration.seconds(5)
            /// Mudlet gives a channel 30 s from its offer to open (its TRemotePeer::csmOpenTimeoutMs)
            public var open = Duration.seconds(30)

            public init() {}
        }

        /// Google's public ones, as Android's and Mudlet's (its TRemoteAccess::defaultIceServers)
        public static let publicSTUN = ["stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302"]

        private let pairing: RemotePairing
        private let introducer: any RemoteIntroducer
        let stunServers: [String]
        let timing: Timing

        /// A STUN server, `stun:<host>:<port>`, tells this device the address the internet sees it at, and so sees it. Each
        /// `open()` asks one, picked at random. With none, a PC is reached only where this device's own addresses are.
        public init(
            pairing: RemotePairing, introducer: any RemoteIntroducer, stunServers: [String] = publicSTUN,
            timing: Timing = Timing()
        ) {
            self.pairing = pairing
            self.introducer = introducer
            self.stunServers = stunServers
            self.timing = timing
        }

        public func open() async throws -> any RemoteChannel {
            let peer = try RtcPeer(stunServers: stunServers)
            do {
                try await connect(peer)
                try Task.checkCancellation()
                return peer
            } catch {
                peer.close()
                throw error
            }
        }

        private func connect(_ peer: RtcPeer) async throws {
            var events = peer.events.makeAsyncIterator()
            let gathering = Task {
                try await Task.sleep(for: timing.gather)
                peer.gatheredEnough()
            }
            let gathered = await events.next()
            gathering.cancel()
            guard gathered == .gathered, let offer = peer.offer, let own = RemoteSDP.fingerprint(offer) else {
                throw RemoteFailure.failed("this device could not make an offer")
            }

            // Closing the peer ends the wait for its events; each wait ends too when this task is cancelled
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    try await Task.sleep(for: timing.open)
                    peer.close()
                    throw RemoteFailure.noAnswer
                }
                group.addTask {
                    let answer = try await introducer.answer(to: offer, mac: pairing.proof(of: own), from: pairing)
                    // libdatachannel holds the PC to the answer's fingerprint, so this is what keeps another PC out
                    guard RemoteSDP.fingerprint(answer) == pairing.fingerprint else { throw RemoteFailure.wrongPC }
                    try peer.take(answer: answer)
                }
                defer { group.cancelAll() }
                // The time up first means no answer; after one, closing the peer ends the wait below
                try await group.next()
                var reached = false
                while let event = await events.next(), event != .closed {
                    if event == .open { return }
                    // Not a second .gathered, after the time to gather was up
                    if event == .reached { reached = true }
                }
                throw reached
                    ? RemoteFailure.failed("the PC was reached, but gave no channel, or not with its certificate")
                    : .noPath
            }
        }
    }
#endif
