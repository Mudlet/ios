import Foundation

/// What desktop Mudlet draws before a line that came at time, in milliseconds since the epoch, while timestamps show:
/// TBuffer::smTimeStampFormat, "hh:mm:ss.zzz ", with Qt's 24-hour hh and ASCII digits whatever the locale, as Qt's
public func timeStamp(_ time: Int, zone: TimeZone = .current) -> String {
    let (seconds, ms) = time.quotientAndRemainder(dividingBy: 1000)
    let (wholeSeconds, millis) = ms < 0 ? (seconds - 1, ms + 1000) : (seconds, ms)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let at = calendar.dateComponents([.hour, .minute, .second], from: Date(timeIntervalSince1970: TimeInterval(wholeSeconds)))
    func digits(_ n: Int, _ count: Int) -> String {
        let s = String(n)
        return String(repeating: "0", count: max(0, count - s.count)) + s
    }
    return "\(digits(at.hour ?? 0, 2)):\(digits(at.minute ?? 0, 2)):\(digits(at.second ?? 0, 2)).\(digits(millis, 3)) "
}

/// Desktop Mudlet's latency box, from status `lag`: network in seconds, or nil while the game marks no prompts with GA,
/// and processing, each as the engine wrote it, as 0.123
public struct Lag: Sendable, Hashable {
    public var network: String?
    public var processing: String

    public init(network: String?, processing: String) {
        self.network = network
        self.processing = processing
    }

    /// nil for no lag to show: none yet, or the profile has closed
    public static func of(_ status: String?) -> Lag? {
        guard let parts = status?.split(separator: " ", omittingEmptySubsequences: false), parts.count == 2 else { return nil }
        return Lag(network: parts[0] == "-" ? nil : String(parts[0]), processing: String(parts[1]))
    }
}
