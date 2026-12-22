import Foundation

#if canImport(FoundationXML)
    import FoundationXML
#endif

/// Takes the player's secrets out of a report's text: each of passwords becomes [password] and each of logins [login],
/// ignoring case, as written and in the escaped forms a log line may carry them in (JSON's or C's backslashes, a URL's
/// percent-encoding), and the secret of a kept pairing with a PC on its own too. Each of the profiles' names becomes
/// [profile] and each of their game hosts [game address] in the same forms, but only where no letter touches it, so
/// that a profile named "a" leaves the words holding an "a" be.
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
            let parts = secrets.compactMap { RemotePairing(json: $0)?.secretText }
            for text in (secrets + parts).flatMap(Self.forms) where seen.insert(text.lowercased()).inserted {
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
        let encoded = FormEncoding.encode(secret)
        var forms: [String] = []
        for form in [secret, escaped, encoded, encoded.replacingOccurrences(of: "+", with: "%20")] where !forms.contains(form) {
            forms.append(form)
        }
        return forms
    }
}

/// The profiles' names, game hosts and logins, their proxies' hosts and logins, and the passwords an earlier Mudlet
/// left in a profile's folder, as the engine keeps them there.
public struct StoredProfiles: Sendable, Hashable {
    public var names: [String]
    public var hosts: [String]
    public var logins: [String]
    public var proxyHosts: [String]
    public var proxyLogins: [String]
    public var passwords: [String]

    public init(
        names: [String], hosts: [String], logins: [String], proxyHosts: [String] = [], proxyLogins: [String] = [],
        passwords: [String] = []
    ) {
        self.names = names
        self.hosts = hosts
        self.logins = logins
        self.proxyHosts = proxyHosts
        self.proxyLogins = proxyLogins
        self.passwords = passwords
    }

    // The profile items Mudlet keeps a secret in (MudletApp::profileDataItemHoldsSecret): a game password from before
    // Mudlet kept them in the keychain, and the IRC client's
    private static let secretItems = ["password", "irc_password"]

    /// Read from profilesDir, the engine's `profiles` folder; nil if it, or a profile's host, login or secret, is
    /// unreadable. The proxy is each of a profile's saved files' (`current/*.xml`), as an older one may be loaded. A
    /// missing folder holds no profiles, unless the engine lists one: then its profiles are elsewhere, and nil.
    public static func read(_ profilesDir: URL, engineListsProfiles: Bool) -> StoredProfiles? {
        let files = FileManager.default
        if !files.fileExists(atPath: profilesDir.path) {
            return engineListsProfiles ? nil : StoredProfiles(names: [], hosts: [], logins: [])
        }
        guard let items = try? files.contentsOfDirectory(at: profilesDir, includingPropertiesForKeys: [.isDirectoryKey]) else { return nil }
        let folders = items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        var read = StoredProfiles(names: folders.map(\.lastPathComponent), hosts: [], logins: [])
        for folder in folders {
            guard let host = item(folder, "url"), let login = item(folder, "login") else { return nil }
            read.hosts.append(host)
            read.logins.append(login)
            for name in secretItems {
                guard let secret = item(folder, name) else { return nil }
                if !secret.isEmpty { read.passwords.append(secret) }
            }
            guard let saved = savedProxies(folder) else { return nil }
            read.proxyHosts += saved.compactMap { $0.host.isEmpty ? nil : $0.host }
            read.proxyLogins += saved.compactMap { $0.user.isEmpty ? nil : $0.user }
            read.passwords += saved.compactMap { $0.password.isEmpty ? nil : $0.password }
        }
        return read
    }

    private static func item(_ folder: URL, _ name: String) -> String? {
        let file = folder.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: file.path) { return "" }
        guard let bytes = try? Data(contentsOf: file) else { return nil }
        return readQString(bytes)
    }

    // The proxy of each of the profile's saved files, its password too, which a Mudlet before 4.20 wrote there as it is;
    // nil if a file cannot be read. A file with no Host element, as a broken one, has none: the engine cannot load
    // it, so cannot log what it holds.
    private static func savedProxies(_ folder: URL) -> [(host: String, user: String, password: String)]? {
        let current = folder.appendingPathComponent("current")
        guard FileManager.default.fileExists(atPath: current.path) else { return [] }
        guard let saved = try? FileManager.default.contentsOfDirectory(at: current, includingPropertiesForKeys: nil) else {
            return nil
        }
        var proxies: [(host: String, user: String, password: String)] = []
        for file in saved where file.pathExtension.lowercased() == "xml" {
            guard let head = hostHead(file) else { return nil }
            let reader = HostAttributes()
            let parser = XMLParser(data: head)
            parser.delegate = reader
            _ = parser.parse()
            if let host = reader.attributes {
                proxies.append(
                    (host["mProxyAddress"] ?? "", host["mProxyUsername"] ?? "", host["mProxyPassword"] ?? ""))
            }
        }
        return proxies
    }
}

extension StoredProfiles {
    /// The start of a save, read through its Host element's start tag, or to its end if it has none; nil if it cannot
    /// be read, where a parse's failure would not tell a read's from a broken file's. A raw "<" cannot be in an
    /// attribute's value, so the first after "<Host" ends the tag, and the megabytes of scripts after it are not read.
    static func hostHead(_ file: URL, chunk: Int = 64 * 1024) -> Data? {
        var head = Data()
        do {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            while let more = try handle.read(upToCount: chunk), !more.isEmpty {
                head.append(more)
                if let end = hostTagEnd(head), end < head.endIndex { break }
            }
        } catch {
            return nil
        }
                return head
    }

    // Where the first "<" after the Host start tag's name is, the tag's end being before it; nil until it has been
    // read. "<HostPackage", which comes first, is not it.
    private static func hostTagEnd(_ head: Data) -> Data.Index? {
        let name = Data("<Host".utf8)
        var from = head.startIndex
        while let at = head.range(of: name, in: from..<head.endIndex) {
            guard at.upperBound < head.endIndex else { return nil }
            let next = head[at.upperBound]
            if next == UInt8(ascii: ">") || next == 0x20 || next == 0x09 || next == 0x0A || next == 0x0D {
                return head[at.upperBound...].firstIndex(of: UInt8(ascii: "<"))
            }
            from = at.upperBound
        }
        return nil
    }
}

// The attributes of a profile file's Host element, which comes before its scripts and so near the start of what may be
// megabytes; the parse stops there
private final class HostAttributes: NSObject, XMLParserDelegate {
    var attributes: [String: String]?

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String]
    ) {
        if name == "Host" {
            self.attributes = attributes
            parser.abortParsing()
        }
    }
}

/// What a report takes out of its text: every password the app keeps (passwords, nil if any could not be read), and
/// each profile's name, game host, login, proxy host and proxy login, as the engine's files hold them (stored, nil if
/// unreadable) and as the engine lists them now (known, and the open profiles' proxies, nil if one could not be read),
/// which holds one changed since the files were written. A proxy's host goes as a game's address, its login as
/// a login. complete is false where something could not be read, so could not be taken out, and the report then leaves
/// the log out.
public func reportRedaction(passwords: [String]?, stored: StoredProfiles?, known: [Profile], proxies: [Proxy]?) -> (
    redactor: Redactor, complete: Bool
) {
    func cleaned(_ texts: [String]) -> [String] {
        var seen = Set<String>()
        return texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    let openProxies = proxies ?? []
    let redactor = Redactor(
        // A password is taken out as it is: its spaces are part of it
        passwords: (passwords ?? []) + (stored?.passwords ?? []),
        logins: cleaned((stored?.logins ?? []) + known.map(\.login) + (stored?.proxyLogins ?? []) + openProxies.map(\.user)),
        names: cleaned((stored?.names ?? []) + known.map(\.name)),
        hosts: cleaned((stored?.hosts ?? []) + known.map(\.host) + (stored?.proxyHosts ?? []) + openProxies.map(\.host)))
    return (redactor, passwords != nil && stored != nil && proxies != nil)
}

/// The newest count lines; while reading, no more than twice that many are held, as a log can be long
public func newestLines(_ lines: some Sequence<String>, keeping count: Int) -> [String] {
    precondition(count >= 0)
    var kept: [String] = []
    for line in lines {
        kept.append(line)
        if kept.count >= count * 2 { kept.removeFirst(kept.count - count) }
    }
    return Array(kept.suffix(count))
}

/// A report's header and its whole text, each redacted from the raw header once: redacting them again would take a
/// profile named as a placeholder's word, such as "profile", out of the placeholder
public func redactedReport(
    header: [String], crash: CrashReport? = nil, log: [String]?, redactor: Redactor
) -> (header: [String], text: String) {
    (header.map(redactor.redact), composeReport(header: header, crash: crash, log: log, redactor: redactor))
}

/// The text of a report: header (the versions, the device, the recent exits), the last crash, if iOS reported one, its
/// message only with the log, as it may hold what that is left out for, and then as many of log's newest lines
/// as fit in maxChars UTF-16 units, every line through redactor first. A nil log is left out, as when a secret could
/// not be read and so could not be taken out of it.
public func composeReport(
    header: [String], crash: CrashReport? = nil, log: [String]?, redactor: Redactor, maxChars: Int = maxReportChars
) -> String {
    var top = header.map(redactor.redact).joined(separator: "\n") + "\n\n"
    if let crash {
        // Cut once redacted, as a cut through a secret would leave a part of it
        let message = log == nil ? nil : crash.message.map { redactor.redact("Message: \($0)").prefix(CrashReport.mostText) }
        top += ((["The last crash, as iOS reported it:"] + crash.lines).map(redactor.redact)
            + [message].compactMap(\.self).map(String.init) + crash.stack).joined(separator: "\n") + "\n\n"
    }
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
    return "\(issuesUrl)?body=" + FormEncoding.encode(body).replacingOccurrences(of: "+", with: "%20")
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
public let logWithheld = "Log: left out, as a saved password or a profile's name, game address, login or proxy could not be read to take it out of the log."

