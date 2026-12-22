#if DEBUG
    import Foundation
    import MudletCore
    import Synchronization

    /// A PC that says what it is given, for the tests and the UI tests' screens: each opening of a channel gets the
    /// next of `runs`, then no more answer.
    final class ScriptedPC: RemoteWayIn {
        private let runs: Mutex<[[String]]>
        private let failure: RemoteFailure
        private let channel = Mutex<Channel?>(nil)

        init(_ runs: [[String]], then failure: RemoteFailure = .noAnswer) {
            self.runs = Mutex(runs)
            self.failure = failure
        }

        func open() async throws -> any RemoteChannel {
            guard let run = runs.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) else { throw failure }
            let channel = Channel(run)
            self.channel.withLock { $0 = channel }
            return channel
        }

        /// What this device has sent on the channel now open
        var heard: [String] { channel.withLock { $0?.heard ?? [] } }

        func say(_ message: String) { channel.withLock { $0?.say(message) } }

        /// Ends the channel, as Mudlet closing there does
        func drop() { channel.withLock { $0?.close() } }

        static func hello(_ instance: String = "pc-1") -> String {
            #"{"t":"hello","v":54,"pid":7,"instance":"\#(instance)"}"#
        }

        static func line(_ seq: Int, _ text: String) -> String {
            #"{"t":"line","seq":\#(seq),"text":"\#(text)","runs":[],"prompt":false,"time":0}"#
        }

        static func status(_ key: String, _ value: String) -> String {
            #"{"t":"status","key":"\#(key)","value":"\#(value)"}"#
        }

        static func synced(_ seq: Int) -> String { #"{"t":"synced","seq":\#(seq)}"# }

        /// A pairing with it, as its link says it
        static let link: String = {
            let fingerprint = Array(repeating: "AB", count: 32).joined(separator: ":")
            let json =
                #"{"s":"wss://intro.example.org/ws","id":"\#(String(repeating: "B", count: 22))","#
                + #""fp":"\#(fingerprint)","k":"\#(String(repeating: "A", count: 43))"}"#
            let payload = Data(json.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            return "https://intro.example.org/#" + payload
        }()

        private final class Channel: RemoteChannel {
            let messages: AsyncStream<String>
            private let message: AsyncStream<String>.Continuation
            private let sent = Mutex<(open: Bool, texts: [String])>((true, []))

            init(_ run: [String]) {
                (messages, message) = AsyncStream.makeStream()
                run.forEach { message.yield($0) }
            }

            var heard: [String] { sent.withLock { $0.texts } }

            func say(_ text: String) { message.yield(text) }

            func send(_ text: String) -> Bool {
                sent.withLock {
                    if $0.open { $0.texts.append(text) }
                    return $0.open
                }
            }

            func close() {
                sent.withLock { $0.open = false }
                message.finish()
            }
        }
    }
#endif
