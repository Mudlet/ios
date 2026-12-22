import Foundation

// The part of Android's engine protocol (its docs/protocol.md) that Mudlet on a PC speaks on the data channel, as
// "Playing through Mudlet on a PC" there lists it and desktop's TRemoteEngine implements it: this is the one place in
// the app that knows the wire format. Followed at Mudlet/android dcd207f (#367) and Mudlet/Mudlet ff2efa6 (#13425), both
// not merged yet. Each message on the channel is one JSON object, with no length before it.

/// The protocol's version, which both ends must have (Protocol.kt's PROTOCOL_VERSION).
public enum RemoteProtocol {
    public static let version = 54
}

/// What Mudlet on the PC tells this device.
public enum RemoteMessage: Sendable, Hashable {
    /// The answer to `hello`: `instance` differs for each run of the PC's engine, whose lines' `seq` start again at 1
    case hello(instance: String)
    /// A finished line; `time` is when it came, in milliseconds since the epoch, and `replay` true for one in the answer
    /// to `hello`, whether or not this device had it
    case line(seq: Int64, text: String, runs: [ColorRun], isPrompt: Bool, time: Int64, replay: Bool)
    /// A script changed that line where it stands
    case lineUpdated(seq: Int64, text: String, runs: [ColorRun], isPrompt: Bool)
    case lineDeleted(seq: Int64)
    /// The line still being written below the last one; empty for none
    case tail(text: String, runs: [ColorRun], isPrompt: Bool, time: Int64)
    /// The console was emptied, the tail with it: no empty `tail` need follow
    case clear
    /// That many lines were let go of before this device could be sent them; they came before the next line
    case gap(skipped: Int64)
    case status(key: String, value: String)
    case hiddenInput(Bool)
    /// Ends the answer to `hello`: the `seq` of the last line sent then, which is not the newest where the channel is slow
    case synced(seq: Int64)
    /// The answer to the `ping` of that id, sent after all Mudlet had sent before it
    case pong(Int)
    /// A request was refused, as "send: no profile is open", or the `hello`, as "expected hello with v=54".
    /// A `sendHidden` or `dismissHidden` is refused with the status `sendError` instead
    case error(String)
    /// Another phone has taken this one's place, and the channel ends
    case replaced
    /// One this app does not know, which it ignores
    case unknown(String)

    /// A message as it came off the channel. Throws for what is not one, which ends the connection, as on Android.
    public init(json: String) throws {
        do {
            self = try Self.decoder.decode(Wire.self, from: Data(json.utf8)).message
        } catch {
            // Qt writes half of a surrogate pair, which a script or a game can put in a line, as an escape on its own,
            // and Foundation reads no JSON with one: such a line, sent again at each reconnect, would keep it from
            // ever connecting
            guard let mended = Self.withoutLoneSurrogates(json) else { throw error }
            self = try Self.decoder.decode(Wire.self, from: Data(mended.utf8)).message
        }
    }

    // Not RemoteMessage's own Decodable, which would be a way past init(json:)'s mending
    private struct Wire: Decodable {
        let message: RemoteMessage

        private enum Key: String, CodingKey {
            case t, id, instance, seq, text, runs, prompt, time, replay, deleted, skipped, key, value, wanted, message, reason
        }

        init(from decoder: any Decoder) throws {
            let fields = try decoder.container(keyedBy: Key.self)
            func read<T: Decodable>(_ key: Key, or absent: T) throws -> T {
                try fields.decodeIfPresent(T.self, forKey: key) ?? absent
            }
            let type = try fields.decode(String.self, forKey: .t)
            switch type {
            case "hello": message = .hello(instance: try read(.instance, or: ""))
            case "line":
                let text = try fields.decode(String.self, forKey: .text)
                message = .line(
                    seq: try fields.decode(Int64.self, forKey: .seq), text: text, runs: try Self.runs(fields, of: text),
                    isPrompt: try read(.prompt, or: false), time: try read(.time, or: 0), replay: try read(.replay, or: false))
            case "lineUpdated":
                let seq = try fields.decode(Int64.self, forKey: .seq)
                if try read(.deleted, or: false) {
                    message = .lineDeleted(seq: seq)
                } else {
                    let text = try read(.text, or: "")
                    message = .lineUpdated(
                        seq: seq, text: text, runs: try Self.runs(fields, of: text), isPrompt: try read(.prompt, or: false))
                }
            case "tail":
                let text = try read(.text, or: "")
                message = .tail(
                    text: text, runs: try Self.runs(fields, of: text), isPrompt: try read(.prompt, or: false),
                    time: try read(.time, or: 0))
            case "clear": message = .clear
            case "gap": message = .gap(skipped: try read(.skipped, or: 0))
            case "status":
                message = .status(key: try fields.decode(String.self, forKey: .key), value: try read(.value, or: ""))
            case "hiddenInput": message = .hiddenInput(try read(.wanted, or: false))
            case "synced": message = .synced(seq: try read(.seq, or: 0))
            case "pong": message = .pong(try read(.id, or: 0))
            case "error":
                message = try read(.reason, or: "") == "replaced" ? .replaced : .error(try read(.message, or: ""))
            default: message = .unknown(type)
            }
        }

        // [start, length, fg], then bg and attributes, then link (docs/protocol.md, "Runs"). The PC serves no links, so
        // one is dropped, as nothing could follow it. A run past the text's end is cut to it: the console draws by them
        private static func runs(_ fields: KeyedDecodingContainer<Key>, of text: String) throws -> [ColorRun] {
            let end = text.utf16.count
            return try (fields.decodeIfPresent([[Int]].self, forKey: .runs) ?? []).compactMap { run in
                guard run.count >= 3 else {
                    throw DecodingError.dataCorruptedError(forKey: .runs, in: fields, debugDescription: "a run of \(run.count)")
                }
                guard (0..<end).contains(run[0]), run[1] > 0 else { return nil }
                return ColorRun(
                    start: run[0], length: min(run[1], end - run[0]), fg: run[2], bg: run.count > 3 ? run[3] : -1,
                    attributes: TextAttributes(rawValue: run.count > 4 ? run[4] : 0))
            }
        }
    }

    private static let decoder = JSONDecoder()

    /// The JSON with the escape of each half of a surrogate pair that stands alone made U+FFFD's, which is as long in
    /// UTF-16, so the runs keep their places; nil when there is none.
    static func withoutLoneSurrogates(_ json: String) -> String? {
        var bytes = Array(json.utf8)
        // The surrogate the escape at that place writes; nil for another escape, or none
        func surrogate(_ at: Int) -> UInt16? {
            guard at + 6 <= bytes.count, bytes[at] == UInt8(ascii: "\\"), bytes[at + 1] == UInt8(ascii: "u"),
                  let unit = UInt16(String(decoding: bytes[(at + 2)..<(at + 6)], as: UTF8.self), radix: 16),
                  (0xD800...0xDFFF).contains(unit)
            else { return nil }
            return unit
        }
        var mended = false
        var at = 0
        while at < bytes.count {
            guard bytes[at] == UInt8(ascii: "\\") else {
                at += 1
                continue
            }
            guard let unit = surrogate(at) else {
                // Past what is escaped too, which may be a backslash
                at += 2
                continue
            }
            if unit < 0xDC00, let low = surrogate(at + 6), low >= 0xDC00 {
                at += 12
                continue
            }
            bytes.replaceSubrange((at + 2)..<(at + 6), with: "FFFD".utf8)
            mended = true
            at += 6
        }
        return mended ? String(decoding: bytes, as: UTF8.self) : nil
    }
}

/// What this device asks of Mudlet on the PC: all it takes, as it answers any other request with an `error`.
public enum RemoteRequest: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// First on each channel. `have`: the PC's instance last attached to and the last line had of it, so that only the
    /// lines after it are sent
    case hello(have: Position?)
    /// Answered by `pong` with its id
    case ping(Int)
    /// A command line, or several with line breaks between them
    case send(String)
    /// What the player typed while the game hides input, as a password
    case sendHidden(String)
    case dismissHidden
    /// Connects the profile open there to its own address: the PC takes no other
    case connect
    case disconnect

    /// A line of one run of the PC's engine
    public struct Position: Sendable, Hashable {
        public var instance: String
        public var lastSeq: Int64

        public init(instance: String, lastSeq: Int64) {
            self.instance = instance
            self.lastSeq = lastSeq
        }
    }

    /// The message as it goes on the channel. A `sendHidden`'s holds what was typed: it is not to be logged.
    public var json: String {
        var fields: [String: Any]
        switch self {
        case .hello(let have):
            fields = ["t": "hello", "v": RemoteProtocol.version, "client": "ios"]
            if let have {
                fields["instance"] = have.instance
                fields["lastSeq"] = have.lastSeq
            }
        case .ping(let id): fields = ["t": "ping", "id": id]
        case .send(let text): fields = ["t": "send", "text": text]
        case .sendHidden(let text): fields = ["t": "sendHidden", "text": text]
        case .dismissHidden: fields = ["t": "dismissHidden"]
        case .connect: fields = ["t": "connect"]
        case .disconnect: fields = ["t": "disconnect"]
        }
        // Only strings and numbers, which JSONSerialization always writes
        let data = try! JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    // What the player types can be a password, hidden or not, so a log of a request names only its kind
    public var description: String {
        switch self {
        case .hello(let have): "hello(\(have.map { "\($0.instance) \($0.lastSeq)" } ?? "new"))"
        case .ping: "ping"
        case .send: "send"
        case .sendHidden: "sendHidden"
        case .dismissHidden: "dismissHidden"
        case .connect: "connect"
        case .disconnect: "disconnect"
        }
    }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
