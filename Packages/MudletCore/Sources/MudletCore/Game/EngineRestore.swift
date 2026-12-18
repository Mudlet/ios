/// The engine's status `restore` (Android's docs/protocol.md, "The restore status"), which IEngineHost.engineStatus
/// gives: how libmudlet's engine, started again after the one before it was killed, brings back the profile that one
/// ran. Its value is a phase, then what the phase is about. The line the UI shows for each is the app's own text;
/// Android's English is given with each.
public enum EngineRestore: Sendable, Hashable {
    /// "The engine restarted: loading profile <profile> again"
    case restoring(profile: String)
    /// "The engine restarted: profile <profile> restored, not connected as it was not before"
    case restored(profile: String)
    /// "The engine restarted again: profile restored, reconnecting to <target> in <seconds> s"
    case waiting(seconds: String, target: String)
    /// "The engine restarted: profile restored, reconnecting to <target>"
    case reconnecting(target: String)
    /// "Reconnected to <target> after the engine restarted"
    case reconnected(target: String)
    /// "Could not reconnect to <target> yet; the profile tries again on its own"
    case retrying(target: String)
    /// "Could not reconnect to <target> after the engine restarted"
    case notReconnected(target: String)
    /// "Restoring the profile was cancelled"
    case cancelled
    /// "The engine restarted, but could not load the profile again: <reason>"
    case failed(reason: String)
    /// "The engine keeps stopping (restored <times> times in <minutes> minutes): the profile was not restored"
    case gaveUp(times: String, minutes: String)
    /// A phase this app does not know yet: "Engine restore: <value>", the value as it came
    case other(value: String)

    public static let statusKey = "restore"

    /// Every phase, as Android's docs/protocol.md lists them.
    public static let phases = [
        "restoring", "restored", "waiting", "reconnecting", "reconnected", "retrying", "notReconnected", "cancelled",
        "failed", "gaveUp",
    ]

    /// The marker line for the UI to add when the status goes from previous to value, or nil if nothing new happened:
    /// the engine resends every status each time a UI attaches.
    public static func marker(previous: String?, value: String?) -> EngineRestore? {
        guard let value, value != previous else { return nil }
        return of(value)
    }

    /// What a value of the status says.
    public static func of(_ value: String) -> EngineRestore {
        let phase = before(value)
        let detail = after(value, missing: "")
        switch phase {
        case "restoring": return .restoring(profile: detail)
        case "restored": return .restored(profile: detail)
        case "waiting": return .waiting(seconds: before(detail), target: after(detail, missing: detail))
        case "reconnecting": return .reconnecting(target: detail)
        case "reconnected": return .reconnected(target: detail)
        case "retrying": return .retrying(target: detail)
        case "notReconnected": return .notReconnected(target: detail)
        case "cancelled": return .cancelled
        case "failed": return .failed(reason: detail)
        case "gaveUp": return .gaveUp(times: before(detail), minutes: after(detail, missing: detail))
        default: return .other(value: value)
        }
    }

    // Kotlin's substringBefore(' ') and substringAfter(' '), which find the space among UTF-16 units, not characters,
    // and give the whole text, or missing, when it has none
    private static func before(_ text: String) -> String {
        text.utf16.firstIndex(of: space).map { String(Substring(text.utf16[..<$0])) } ?? text
    }

    private static func after(_ text: String, missing: String) -> String {
        text.utf16.firstIndex(of: space).map { String(Substring(text.utf16[text.utf16.index(after: $0)...])) } ?? missing
    }

    private static let space = UInt16(UInt8(ascii: " "))
}
