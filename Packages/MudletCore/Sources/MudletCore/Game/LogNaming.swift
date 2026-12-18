/// How Mudlet names a new log of a game, desktop Mudlet's "Log format": by the date and time logging starts, so each
/// log is a file of its own, by its day or month, which gathers each day's or month's logs in one file, or by the
/// name the player gave (named, `logFileName`). mudletValue is the `logFileNameFormat` that `setConfig()` takes, in
/// the order desktop's preferences list them.
public enum LogNameFormat: Sendable, Hashable, CaseIterable {
    case dateAndTime
    case dateTTime
    case day
    case month
    case named

    public var mudletValue: String {
        switch self {
        case .dateAndTime: "yyyy-MM-dd#HH-mm-ss"
        case .dateTTime: "yyyy-MM-ddTHH-mm-ss"
        case .day: "yyyy-MM-dd"
        case .month: "yyyy-MM"
        case .named: ""
        }
    }
}

/// The end of a log's file name, which "Save log files in HTML format" (html) decides, as Mudlet names it
public func logFileExtension(html: Bool) -> String { html ? ".html" : ".txt" }

/// Whether Mudlet refuses name as a log's name: one with a path separator, which would put the log in another folder
public func logFileNameRefused(_ name: String) -> Bool {
    name.unicodeScalars.contains { $0 == "/" || $0 == "\\" }
}
