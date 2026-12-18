/// How Mudlet names a new log of a game, desktop Mudlet's "Log format": by the date and time logging starts, so each
/// log is a file of its own, by its day or month, which gathers each day's or month's logs in one file, or by the
/// name the player gave (named, `logFileName`). mudletValue is the `logFileNameFormat` that `setConfig()` takes, in
/// the order desktop's preferences list them. The raw values are Android's constant names, which the app's setting
/// stores (`AppSetting.logNameFormat`), so they are stored names.
public enum LogNameFormat: String, Sendable, Hashable, CaseIterable {
    case dateAndTime = "DATE_AND_TIME"
    case dateTTime = "DATE_T_TIME"
    case day = "DAY"
    case month = "MONTH"
    case named = "NAMED"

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
