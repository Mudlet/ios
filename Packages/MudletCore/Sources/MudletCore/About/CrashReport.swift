import Foundation

/// iOS's own report of a crash, which MetricKit hands the app as it next starts, for a problem report to hold: read from
/// the JSON of an `MXDiagnosticPayload`. Its stack is of offsets into the app's binaries, which the build's dSYM turns
/// into names (`CONTRIBUTING.md`, "Reading a crash report").
public struct CrashReport: Sendable, Hashable {
    /// What it says, in English, as the issues a report goes to are
    public var lines: [String]
    /// The stack and its binaries, with nothing of the player's in them: a report has them as they are, as a profile
    /// named Mudlet, or a login of two hexadecimal digits, taken out of them would leave them unreadable
    public var stack: [String]

    /// The most frames of the stack told: a crash by endless recursion has as many as fit in memory
    static let mostFrames = 128
    /// The most characters of a line a report has, which leaves it its room for the log
    static let mostText = 1000

    /// The newest crash of the payload; nil for one with none, as of a hang alone, or that is no such JSON
    public init?(payload: Data) {
        guard let root = (try? JSONSerialization.jsonObject(with: Self.shallow(payload))) as? [String: Any],
            let crash = (root["crashDiagnostics"] as? [[String: Any]])?.last
        else { return nil }
        let about = crash["diagnosticMetaData"] as? [String: Any] ?? [:]
        func text(_ key: String) -> String? {
            switch about[key] {
            case let text as String: text.isEmpty ? nil : Self.oneLine(text)
            case let number as NSNumber: number.stringValue
            default: nil
            }
        }
        let version = "\(text("appVersion") ?? "?") (\(text("appBuildVersion") ?? "?"))"
        let began = root["timeStampBegin"] as? String ?? "?"
        let ended = root["timeStampEnd"] as? String ?? "?"
        lines = [
            "Mudlet \(version), \(text("osVersion") ?? "?"), \(text("deviceType") ?? "?")",
            "Between \(began) and \(ended)",
            "Exception type \(text("exceptionType") ?? "?"), code \(text("exceptionCode") ?? "?"), "
                + "signal \(text("signal") ?? "?")",
        ]
        if let reason = text("terminationReason") { lines.append("Ended for: \(reason)") }
        if let region = text("virtualMemoryRegionInfo") { lines.append("Memory: \(region)") }
        // Not its message, which may name what is the player's, some of it since renamed or deleted: no redaction finds that
        if let thrown = about["objectiveCexceptionReason"] as? [String: Any] {
            let named = [thrown["exceptionName"], thrown["className"]].map { $0 as? String ?? "?" }
            lines.append("Exception \(named[0]), of class \(named[1])")
        }
        stack = Self.stack(crash["callStackTree"] as? [String: Any] ?? [:])
    }

    /// The stack of the thread that crashed, each frame as "Mudlet + 0x1a2b", then the binaries' UUIDs, which say whose
    /// dSYM it is
    private static func stack(_ tree: [String: Any]) -> [String] {
        let stacks = tree["callStacks"] as? [[String: Any]] ?? []
        guard let stack = stacks.first(where: { $0["threadAttributed"] as? Bool == true }) ?? stacks.first else {
            return ["No stack"]
        }
        var lines = ["Stack:"]
        var binaries: [(name: String, uuid: String)] = []
        var frame = (stack["callStackRootFrames"] as? [[String: Any]])?.first
        var count = 0
        while let at = frame, count < mostFrames {
            let name = at["binaryName"] as? String ?? "?"
            let offset = (at["offsetIntoBinaryTextSegment"] as? NSNumber)?.uint64Value
            lines.append("  \(count) \(name) + \(offset.map { "0x" + String($0, radix: 16) } ?? "?")")
            if let uuid = at["binaryUUID"] as? String, !binaries.contains(where: { $0.uuid == uuid }) {
                binaries.append((name, uuid))
            }
            frame = (at["subFrames"] as? [[String: Any]])?.first
            count += 1
        }
        if frame != nil { lines.append("  (more frames left out)") }
        return lines + ["Binaries:"] + binaries.map { "  \($0.name) \($0.uuid)" }
    }

    /// The JSON with what is nested deeper than its reader takes, 512 levels, emptied: each frame of a stack is in the
    /// one before it, two levels down, and a crash by endless recursion has hundreds
    private static func shallow(_ json: Data) -> Data {
        let most = 400
        var kept = Data(capacity: json.count)
        var depth = 0
        var inString = false
        var escaped = false
        for byte in json {
            if inString {
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
                if depth <= most { kept.append(byte) }
                continue
            }
            switch byte {
            case UInt8(ascii: "\""): inString = true
            case UInt8(ascii: "["), UInt8(ascii: "{"):
                depth += 1
                // The first too deep is kept, with nothing in it
                if depth == most + 1 { kept.append(byte) }
            case UInt8(ascii: "]"), UInt8(ascii: "}"):
                if depth == most + 1 { kept.append(byte) }
                depth -= 1
                if depth >= most { continue }
            default: break
            }
            if depth <= most { kept.append(byte) }
        }
        return kept
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
