import Foundation

/// What desktop Mudlet draws before a line that came at `time` while timestamps show: its TBuffer::smTimeStampFormat,
/// "hh:mm:ss.zzz ", with Qt's 24-hour hh and ASCII digits whatever the locale, as Qt's.
public func timeStamp(_ time: Date, zone: TimeZone = .current) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let parts = calendar.dateComponents([.hour, .minute, .second], from: time)
    // Cut, not rounded, so .9995 never shows as the next second's .000
    let ms = Int((time.timeIntervalSince1970 * 1000).rounded(.down))
    let milliseconds = (ms % 1000 + 1000) % 1000
    return String(format: "%02d:%02d:%02d.%03d ", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0, milliseconds)
}

/// Desktop Mudlet's latency box, from status `lag`: `network` in seconds, or nil while the game marks no prompts with
/// GA, and `processing`, each as the engine wrote it, as 0.123.
public struct Lag: Sendable, Hashable {
    public var network: String?
    public var processing: String

    public init(network: String?, processing: String) {
        self.network = network
        self.processing = processing
    }

    /// Nil for no lag to show: none yet, or the profile has closed
    public init?(status: String?) {
        guard let parts = status?.split(separator: " ", omittingEmptySubsequences: false), parts.count == 2 else { return nil }
        self.init(network: parts[0] == "-" ? nil : String(parts[0]), processing: String(parts[1]))
    }
}
