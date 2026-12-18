import Foundation

/// Takes the player's secrets out of a report's text: each of passwords becomes [password] and each of logins
/// [login], ignoring case, as written and in the escaped forms a log line may carry them in (JSON's or C's
/// backslashes, a URL's percent-encoding). Each of the profiles' names becomes [profile] and each of their game hosts
/// [game address] in the same forms, but only where no letter touches it, so that a profile named "a" leaves the words
/// holding an "a" be.
public struct Redactor: Sendable {
    private struct Form: Sendable {
        let regex: NSRegularExpression
        let label: String
    }

    public static let password = "[password]"
    public static let login = "[login]"
    public static let profile = "[profile]"
    public static let host = "[game address]"

    private let forms: [Form]

    public init(passwords: [String], logins: [String], names: [String], hosts: [String]) {
        var seen = Set<String>()
        var forms: [Form] = []
        for (secrets, label, standsAlone) in [(passwords, Self.password, false), (logins, Self.login, false), (names, Self.profile, true), (hosts, Self.host, true)] {
            for text in secrets.flatMap(Self.forms) where seen.insert(text.lowercased()).inserted {
                forms.append(Form(regex: Self.regex(text, standsAlone: standsAlone), label: label))
            }
        }
        self.forms = forms
    }

    // A digit stops a name only on a side where the name has a digit, so "Realm2" loses "Realm" but "12" keeps a "1"
    private static func regex(_ text: String, standsAlone: Bool) -> NSRegularExpression {
        var pattern = NSRegularExpression.escapedPattern(for: text)
        if standsAlone {
            let first = text.unicodeScalars.first!.properties.numericType == .decimal
            let last = text.unicodeScalars.last!.properties.numericType == .decimal
            pattern = (first ? "(?<![\\p{L}\\p{N}])" : "(?<!\\p{L})") + pattern + (last ? "(?![\\p{L}\\p{N}])" : "(?!\\p{L})")
        }
        // The pattern is a literal between lookarounds, which always compiles
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    /// Every match of every form is found in text as it is, and matches that overlap go as one, under the longest's
    /// label: replacing one form after another would search the labels already put in (a profile named "game" turning
    /// "[game address]" into "[[profile] address]"), and one alternation would take login "ab" out of "abcdef" and
    /// leave the password "bcdef" around it.
    public func redact(_ text: String) -> String {
        let whole = NSString(string: text)
        let matches = forms.flatMap { form in
            form.regex.matches(in: text, range: NSRange(location: 0, length: whole.length)).map { (start: $0.range.location, end: NSMaxRange($0.range), label: form.label) }
        }
        if matches.isEmpty { return text }
        var out = ""
        var at = 0
        var start = -1
        var end = -1
        var label = ""
        var longest = 0
        // Stable, as Kotlin's sortedBy is: of two matches at one place, the earlier form's comes first
        for (s, e, l) in matches.enumerated().sorted(by: { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }).map(\.element) {
            if s >= end {
                if start >= 0 {
                    out += whole.substring(with: NSRange(location: at, length: start - at)) + label
                    at = end
                }
                start = s
                end = e
                label = l
                longest = e - s
            } else {
                end = max(end, e)
                if e - s > longest {
                    label = l
                    longest = e - s
                }
            }
        }
        return out + whole.substring(with: NSRange(location: at, length: start - at)) + label
            + whole.substring(from: end)
    }

    private static func forms(_ secret: String) -> [String] {
        if secret.isEmpty { return [] }
        let escaped = secret.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let encoded = formEncoded(secret)
        var forms: [String] = []
        for form in [secret, escaped, encoded, encoded.replacingOccurrences(of: "+", with: "%20")] where !forms.contains(form) {
            forms.append(form)
        }
        return forms
    }
}

/// The profiles' names, game hosts and logins, as the engine keeps them in its profiles' folders.
public struct StoredProfiles: Sendable, Hashable {
    public var names: [String]
    public var hosts: [String]
    public var logins: [String]

    public init(names: [String], hosts: [String], logins: [String]) {
        self.names = names
        self.hosts = hosts
        self.logins = logins
    }

    /// Read from profilesDir, the engine's `profiles` folder; nil if it, or a profile's host or login, is unreadable
    public static func read(_ profilesDir: URL) -> StoredProfiles? {
        let files = FileManager.default
        if !files.fileExists(atPath: profilesDir.path) { return StoredProfiles(names: [], hosts: [], logins: []) }
        guard let items = try? files.contentsOfDirectory(at: profilesDir, includingPropertiesForKeys: [.isDirectoryKey]) else { return nil }
        let folders = items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        var hosts: [String] = []
        var logins: [String] = []
        for folder in folders {
            guard let host = item(folder, "url"), let login = item(folder, "login") else { return nil }
            hosts.append(host)
            logins.append(login)
        }
        return StoredProfiles(names: folders.map(\.lastPathComponent), hosts: hosts, logins: logins)
    }

    private static func item(_ folder: URL, _ name: String) -> String? {
        let file = folder.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: file.path) { return "" }
        guard let bytes = try? Data(contentsOf: file) else { return nil }
        return readQString(bytes)
    }
}

/// The text of a report: header (the versions, the device, the recent exits) and then as many of log's newest lines
/// as fit in maxChars UTF-16 units, every line through redactor first. A nil log is left out, as when a secret could
/// not be read and so could not be taken out of it.
public func composeReport(header: [String], log: [String]?, redactor: Redactor, maxChars: Int = maxReportChars) -> String {
    let top = header.map(redactor.redact).joined(separator: "\n") + "\n\n"
    guard let log else { return top + logWithheld + "\n" }
    var room = maxChars - top.utf16.count - logHeading.utf16.count - 1 - leftOut(log.count).utf16.count
    var kept: [String] = []
    for line in log.reversed() {
        let clean = redactor.redact(line)
        if clean.utf16.count + 1 > room { break }
        kept.append(clean)
        room -= clean.utf16.count + 1
    }
    let cut = kept.count < log.count ? leftOut(log.count - kept.count) : ""
    return top + logHeading + cut + kept.reversed().map { "\n" + $0 }.joined() + "\n"
}

private func leftOut(_ lines: Int) -> String { "\n(\(lines) older lines left out)" }

/// The address of a new issue on this app's GitHub with summary (the report's header) in its text and room for what
/// happened; GitHub refuses an address much over 8 KB, so the log itself is pasted by the player.
public func newIssueUrl(_ summary: [String]) -> String {
    var body = "**What happened**\n\n\n**What you expected**\n\n\n**Report**\n"
    for line in summary { body += line + "\n" }
    body += "\nThe full report, with the log, is on the clipboard: paste it here.\n"
    return "\(issuesUrl)?body=" + formEncoded(body).replacingOccurrences(of: "+", with: "%20")
}

/// One of Mudlet's profile items, as the engine's ProfileStore writes it: a QString in a QDataStream at Qt_5_12, its
/// length in bytes as a big-endian quint32 (0xFFFFFFFF for a null string), then UTF-16BE. Nil if bytes is not one.
public func readQString(_ bytes: Data) -> String? {
    let bytes = [UInt8](bytes)
    if bytes.count < 4 { return nil }
    let length = bytes[0..<4].reduce(0) { $0 << 8 | Int($1) }
    if length == 0xFFFF_FFFF { return "" }
    if length % 2 != 0 || length > bytes.count - 4 { return nil }
    let units = stride(from: 4, to: 4 + length, by: 2).map { UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1]) }
    return String(decoding: units, as: UTF16.self)
}

public let issuesUrl = "https://github.com/Mudlet/ios/issues/new"

// The player pastes the whole report into a GitHub issue, whose body GitHub refuses over 65,536 characters; the rest
// is room for the issue's own text and what the player writes in it
public let maxReportChars = 60_000

private let logHeading = "Log (newest last):"
public let logWithheld = "Log: left out, as a saved password or a profile's name, game address or login could not be read to take it out of the log."

// java.net.URLEncoder.encode(text, "UTF-8"): letters, digits and . - * _ kept, a space as +, every other byte of its
// UTF-8 as %XX
private func formEncoded(_ text: String) -> String {
    var out = ""
    for byte in text.utf8 {
        switch byte {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "."), UInt8(ascii: "-"), UInt8(ascii: "*"), UInt8(ascii: "_"):
            out.unicodeScalars.append(Unicode.Scalar(byte))
        case UInt8(ascii: " "):
            out.append("+")
        default:
            out.append(String(format: "%%%02X", byte))
        }
    }
    return out
}
