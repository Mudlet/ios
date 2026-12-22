import Foundation

// The part of Android's engine protocol (its docs/protocol.md) that Mudlet on a PC speaks on the data channel, as
// "Playing through Mudlet on a PC" there lists it and desktop's TRemoteEngine implements it: this is the one place in
// the app that knows the wire format. Followed at Mudlet/android dcd207f (#367) and Mudlet/Mudlet 24d3bbb (#13425), both
// not merged yet. Each message on the channel is one JSON object, with no length before it.

/// The protocol's version, which both ends must have (Protocol.kt's PROTOCOL_VERSION).
public enum RemoteProtocol {
    public static let version = 54
}

/// What Mudlet on the PC tells this device.
public enum RemoteMessage: Sendable, Hashable {
    /// The answer to `hello`: `instance` differs for each run of the PC's engine, whose lines' `seq` start again at 1
    case hello(instance: String)
    /// A finished line; `time` is when it came, in milliseconds since the epoch, and `replay` true for one sent again
    case line(seq: Int64, text: String, runs: [ColorRun], isPrompt: Bool, time: Int64, replay: Bool)
    /// A script changed that line where it stands
    case lineUpdated(seq: Int64, text: String, runs: [ColorRun], isPrompt: Bool)
    case lineDeleted(seq: Int64)
    /// The line still being written below the last one; empty for none
    case tail(text: String, runs: [ColorRun], isPrompt: Bool, time: Int64)
    /// The console was emptied
    case clear
    /// That many lines were let go of before this device could be sent them; they came before the next line
    case gap(skipped: Int64)
    case status(key: String, value: String)
    case hiddenInput(Bool)
    /// Ends the answer to `hello`: the newest line's `seq` then
    case synced(seq: Int64)
    case pong
    /// A request was refused, as "send: no profile is open", or the `hello`, as "expected hello with v=54"
    case error(String)
    /// One this app does not know, which it ignores
    case unknown(String)

    /// A message as it came off the channel. Throws for what is not one, which ends the connection, as on Android.
    public init(json: String) throws {
        let wire: Wire
        do {
            wire = try Self.decoder.decode(Wire.self, from: Data(json.utf8))
        } catch {
            // Qt writes half of a surrogate pair, which a script or a game can put in a line, as an escape on its own,
            // and Foundation reads no JSON with one: such a line, sent again at each reconnect, would keep it from
            // ever connecting
            guard let mended = Self.withoutLoneSurrogates(json) else { throw error }
            wire = try Self.decoder.decode(Wire.self, from: Data(mended.utf8))
        }
        let text = wire.text ?? ""
        switch wire.t {
        case "hello": self = .hello(instance: wire.instance ?? "")
        case "line":
            guard let seq = wire.seq, wire.text != nil else { throw Malformed(type: wire.t) }
            self = .line(
                seq: seq, text: text, runs: try wire.colorRuns(), isPrompt: wire.prompt ?? false, time: wire.time ?? 0,
                replay: wire.replay ?? false)
        case "lineUpdated":
            guard let seq = wire.seq else { throw Malformed(type: wire.t) }
            self =
                wire.deleted == true
                ? .lineDeleted(seq: seq)
                : .lineUpdated(seq: seq, text: text, runs: try wire.colorRuns(), isPrompt: wire.prompt ?? false)
        case "tail":
            self = .tail(text: text, runs: try wire.colorRuns(), isPrompt: wire.prompt ?? false, time: wire.time ?? 0)
        case "clear": self = .clear
        case "gap": self = .gap(skipped: wire.skipped ?? 0)
        case "status":
            guard let key = wire.key else { throw Malformed(type: wire.t) }
            self = .status(key: key, value: wire.value ?? "")
        case "hiddenInput": self = .hiddenInput(wire.wanted ?? false)
        case "synced": self = .synced(seq: wire.seq ?? 0)
        case "pong": self = .pong
        case "error": self = .error(wire.message ?? "")
        default: self = .unknown(wire.t)
        }
    }

    /// A message without a field it must have.
    public struct Malformed: Error, Sendable, Hashable {
        public var type: String
    }

    // Every field the messages above have; each has the same type in all of them
    private struct Wire: Decodable {
        var t: String
        var instance: String?
        var seq: Int64?
        var text: String?
        var runs: [[Int]]?
        var prompt: Bool?
        var time: Int64?
        var replay: Bool?
        var deleted: Bool?
        var skipped: Int64?
        var key: String?
        var value: String?
        var wanted: Bool?
        var message: String?

        private enum Key: String, CodingKey {
            case t, instance, seq, text, runs, prompt, time, replay, deleted, skipped, key, value, wanted, message
        }

        // Only what the message's type has is read: another field of a type this app does not know may be of any kind
        init(from decoder: any Decoder) throws {
            let fields = try decoder.container(keyedBy: Key.self)
            func read<T: Decodable>(_ key: Key) throws -> T? { try fields.decodeIfPresent(T.self, forKey: key) }
            t = try fields.decode(String.self, forKey: .t)
            switch t {
            case "hello": instance = try read(.instance)
            case "line", "lineUpdated", "tail":
                seq = try read(.seq)
                text = try read(.text)
                runs = try read(.runs)
                prompt = try read(.prompt)
                time = try read(.time)
                replay = try read(.replay)
                deleted = try read(.deleted)
            case "gap": skipped = try read(.skipped)
            case "status":
                key = try read(.key)
                value = try read(.value)
            case "hiddenInput": wanted = try read(.wanted)
            case "synced": seq = try read(.seq)
            case "error": message = try read(.message)
            default: break
            }
        }

        // [start, length, fg], then bg and attributes, then link (docs/protocol.md, "Runs"). The PC serves no links, so
        // one is dropped, as nothing could follow it. A run past the text's end is cut to it: the console draws by them
        func colorRuns() throws -> [ColorRun] {
            guard let runs, !runs.isEmpty else { return [] }
            let end = (text ?? "").utf16.count
            return try runs.compactMap { run in
                guard run.count >= 3 else { throw Malformed(type: t) }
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
    /// Answered by `pong`
    case ping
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
        case .ping: fields = ["t": "ping", "id": 0]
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
