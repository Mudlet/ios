import Foundation

/// A package of Mudlet's package repository, as its index lists it: name is its `mpackage`, icon a path in the
/// repository
public struct RepositoryPackage: Sendable, Hashable {
    public var name: String
    public var title: String
    public var author: String
    public var version: String
    public var description: String
    public var filename: String
    public var icon: String

    public init(
        name: String, title: String = "", author: String = "", version: String = "", description: String = "",
        filename: String = "", icon: String = ""
    ) {
        self.name = name
        self.title = title
        self.author = author
        self.version = version
        self.description = description
        self.filename = filename
        self.icon = icon
    }
}

/// Downloads url whole; throws for anything but the whole of a successful answer, and for one over maxBytes. The app
/// backs it with URLSession, as PackageRepository's https rules say; the tests with answers of their own, so that they
/// never reach GitHub.
public protocol RepositoryFetch: Sendable {
    func get(_ url: String, timeoutMs: Int, maxBytes: Int64) async throws -> Data
}

/// Why a download from the repository failed, in English, for the log only
public struct RepositoryFetchError: Error, Sendable, Hashable, CustomStringConvertible {
    public var reason: String

    public init(_ reason: String) {
        self.reason = reason
    }

    public var description: String { reason }
}

/// Mudlet's package repository as desktop's Package Manager (dlgPackageManager) and the mpkg package use it: the same
/// index, kept under the same name in the profile's folder, the same addresses, and the same rules for which installed
/// package is the repository's and when it has an update.
public enum PackageRepository {
    public static let indexFile = "mpkg.packages.json"
    public static let indexUrl =
        "https://raw.githubusercontent.com/Mudlet/mudlet-package-repository/refs/heads/main/packages/mpkg.packages.json"
    private static let filesUrl = "https://github.com/Mudlet/mudlet-package-repository/raw/refs/heads/main/packages/"
    private static let iconsUrl = "https://github.com/Mudlet/mudlet-package-repository/raw/refs/heads/main/"

    /// The hosts a request or a redirect may go to: github.com answers for a file with a redirect to
    /// raw.githubusercontent.com
    public static let hosts: Set<String> = ["raw.githubusercontent.com", "github.com"]

    // Desktop's transfer timeouts
    public static let indexTimeoutMs = 20_000
    public static let packageTimeoutMs = 30_000
    public static let iconTimeoutMs = 10_000

    // Desktop has no limits; these are far above today's index (0.4 MB), packages and icons
    public static let maxIndexBytes: Int64 = 16 * 1024 * 1024
    public static let maxPackageBytes: Int64 = 256 * 1024 * 1024
    public static let maxIconBytes: Int64 = 2 * 1024 * 1024

    /// The redirects the app's fetch follows, each checked with allowed before it is
    public static let maxRedirects = 5

    /// The User-Agent of every request, the same for every copy, so that a request tells GitHub nothing about the
    /// player or the device, as the system's default would
    public static let userAgent = "Mudlet"

    /// The index in the profile's folder, where desktop's Package Manager and mpkg keep it
    public static func indexFile(in profileFolder: URL) -> URL {
        profileFolder.appendingPathComponent(indexFile)
    }

    /// The packages of an index, or nil when it is not one: a JSON object with a `packages` array, which desktop also
    /// asks of a download, as a captive portal or a proxy can answer with a page of its own and a success status.
    public static func parse(_ text: String) -> [RepositoryPackage]? {
        guard let root = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
            let packages = root["packages"] as? [Any]
        else { return nil }
        return packages.compactMap { item in
            guard let entry = item as? [String: Any] else { return nil }
            let name = string(entry["mpackage"])
            if name.isEmpty { return nil }
            return RepositoryPackage(
                name: name, title: string(entry["title"]), author: string(entry["author"]),
                version: string(entry["version"]), description: string(entry["description"]),
                filename: string(entry["filename"]), icon: string(entry["icon"]))
        }
    }

    // org.json's optString(): a number as its text, as an index may give a version
    private static func string(_ value: Any?) -> String {
        switch value {
        case let text as String: text
        case let number as NSNumber: number.stringValue
        default: ""
        }
    }

    /// Where entry's file downloads from, or nil when the index names none, which desktop takes as not in the
    /// repository
    public static func fileUrl(_ entry: RepositoryPackage) -> String? {
        fileName(entry).map { filesUrl + encode($0) }
    }

    /// The name entry's file is saved under: the last part of what the index gives, as desktop's QFileInfo::fileName()
    public static func fileName(_ entry: RepositoryPackage) -> String? {
        let last = entry.filename.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        return last.isEmpty || last == "." || last == ".." ? nil : last
    }

    /// Where entry's icon downloads from, or nil for none
    public static func iconUrl(_ entry: RepositoryPackage) -> String? {
        if entry.icon.isEmpty { return nil }
        return iconsUrl + entry.icon.split(separator: "/", omittingEmptySubsequences: false).map { encode(String($0)) }
            .joined(separator: "/")
    }

    /// text percent-encoded as Qt's QUrl::toPercentEncoding() does: all but letters, digits and `-._~`
    public static func encode(_ text: String) -> String {
        var out = ""
        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
                UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"),
                UInt8(ascii: "~"):
                out.unicodeScalars.append(Unicode.Scalar(byte))
            default:
                out += "%" + String(hex[Int(byte >> 4)]) + String(hex[Int(byte & 0xf)])
            }
        }
        return out
    }

    private static let hex = Array("0123456789ABCDEF")

    /// Whether installed is entry: desktop's matchesRepositoryPackage(). The index is keyed by name alone and anyone
    /// can make a package of the same name, so the author must be the same too. A package that gave no details (no
    /// config.lua) has none of desktop's package info, so it never is.
    public static func matches(_ installed: PackageInfo, _ entry: RepositoryPackage) -> Bool {
        let gaveDetails =
            !installed.title.isEmpty || !installed.author.isEmpty || !installed.version.isEmpty
            || !installed.description.isEmpty
        return gaveDetails && installed.name == entry.name && installed.author == entry.author
    }

    /// Whether entry is a newer version of installed: desktop's populatePackagesWithUpdates()
    public static func hasUpdate(_ installed: PackageInfo, _ entry: RepositoryPackage) -> Bool {
        matches(installed, entry) && !installed.version.isEmpty && !entry.version.isEmpty
            && newer(installed.version, entry.version)
    }

    /// Whether repo is a later version than installed, as Qt's QVersionNumber compares them
    public static func newer(_ installed: String, _ repo: String) -> Bool {
        compareVersions(versionNumber(repo), versionNumber(installed)) > 0
    }

    /// The numbers QVersionNumber::fromString() reads from text: each run of digits, after any blanks and a plus sign,
    /// while a dot follows the last, up to the first that is not one or is over Int32.max ("3.0.1-live" is 3, 0, 1).
    public static func versionNumber(_ text: String) -> [Int] {
        let units = Array(text.utf16)
        let blanks: Set<UInt16> = [0x20, 0x09, 0x0A, 0x0B, 0x0C, 0x0D]
        var segments: [Int] = []
        var at = 0
        while true {
            var digits = at
            while digits < units.count && blanks.contains(units[digits]) { digits += 1 }
            if digits < units.count && units[digits] == 0x2B { digits += 1 }
            var end = digits
            while end < units.count && (0x30...0x39).contains(units[end]) { end += 1 }
            if end == digits { break }
            guard let value = Int64(String(decoding: units[digits..<end], as: UTF16.self)), value <= Int32.max else {
                break
            }
            segments.append(Int(value))
            if end < units.count && units[end] == 0x2E { at = end + 1 } else { break }
        }
        return segments
    }

    /// QVersionNumber::compare(): number by number, then the longer is the later, by its next number when that is not 0
    public static func compareVersions(_ a: [Int], _ b: [Int]) -> Int {
        let common = min(a.count, b.count)
        for i in 0..<common where a[i] != b[i] {
            return a[i] < b[i] ? -1 : 1
        }
        if a.count > common { return a[common] != 0 ? sign(a[common]) : 1 }
        if b.count > common { return b[common] != 0 ? -sign(b[common]) : -1 }
        return 0
    }

    private static func sign(_ value: Int) -> Int { value > 0 ? 1 : -1 }

    /// Desktop's search, in every view: the name, title, description or author has text, whatever its case
    public static func found(_ text: String, name: String, title: String, description: String, author: String) -> Bool {
        [name, title, description, author].contains { contains($0, text) }
    }

    /// Desktop's list order, as sorted(by:) takes it: by name whatever its case, then upper case first
    public static func order(_ a: String, _ b: String) -> Bool {
        let byLetters = compare(Array(a.utf16), Array(b.utf16), ignoreCase: true)
        return byLetters != 0 ? byLetters < 0 : compare(Array(a.utf16), Array(b.utf16), ignoreCase: false) < 0
    }

    /// Whether a request or a redirect may go to url: https to one of hosts
    public static func allowed(_ url: String) -> Bool {
        guard let parts = URLComponents(string: url), let host = parts.host else { return false }
        return parts.scheme?.lowercased() == "https" && hosts.contains(host.lowercased()) && parts.user == nil
            && parts.password == nil && (parts.port == nil || parts.port == 443)
    }

    /// The whole of input, which must hold at most maxBytes
    public static func copyAtMost<Bytes: AsyncSequence>(_ input: Bytes, maxBytes: Int64) async throws -> Data
    where Bytes.Element == UInt8 {
        var out = Data()
        for try await byte in input {
            if Int64(out.count) >= maxBytes { throw RepositoryFetchError("over \(maxBytes) bytes") }
            out.append(byte)
        }
        return out
    }

    /// The index kept at file, or nil when there is none
    public static func read(_ file: URL) async throws -> Data? {
        FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
    }

    /// Writes bytes to file whole or not at all, as desktop's QSaveFile does: a reader (mpkg, desktop after a transfer)
    /// sees the old index or the new one, never part of one.
    public static func save(_ file: URL, _ bytes: Data) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: file, options: .atomic)
    }

    // Kotlin's String.compareTo() and contains(), ignoring case or not, as the Android app sorts and searches: by
    // UTF-16 unit, each compared by its own upper and lower case
    private static func compare(_ a: [UInt16], _ b: [UInt16], ignoreCase: Bool) -> Int {
        for i in 0..<min(a.count, b.count) where a[i] != b[i] {
            if !ignoreCase { return Int(a[i]) - Int(b[i]) }
            let upperA = upper(a[i])
            let upperB = upper(b[i])
            if upperA != upperB {
                let lowerA = lower(upperA)
                let lowerB = lower(upperB)
                if lowerA != lowerB { return Int(lowerA) - Int(lowerB) }
            }
        }
        return a.count - b.count
    }

    private static func contains(_ text: String, _ part: String) -> Bool {
        let units = Array(text.utf16)
        let wanted = Array(part.utf16)
        if wanted.isEmpty { return true }
        if wanted.count > units.count { return false }
        return (0...(units.count - wanted.count)).contains { start in
            wanted.indices.allSatisfy { same(units[start + $0], wanted[$0]) }
        }
    }

    private static func same(_ a: UInt16, _ b: UInt16) -> Bool {
        if a == b { return true }
        let upperA = upper(a)
        let upperB = upper(b)
        return upperA == upperB || lower(upperA) == lower(upperB)
    }

    // Java's Character.toUpperCase(char) and toLowerCase(char) map a unit to one unit, by Unicode's simple mappings,
    // which Swift does not give. A capital is the full mapping where that is one unit, else the unit itself: ß stays ß,
    // where its full mapping is SS. A lower case is the first unit of the full mapping: İ is i, where its full mapping
    // is "i̇"
    private static func upper(_ unit: UInt16) -> UInt16 {
        guard let scalar = Unicode.Scalar(UInt32(unit)) else { return unit }
        let mapped = scalar.properties.uppercaseMapping.unicodeScalars
        guard mapped.count == 1, let only = mapped.first, only.value <= 0xFFFF else { return unit }
        return UInt16(only.value)
    }

    private static func lower(_ unit: UInt16) -> UInt16 {
        guard let scalar = Unicode.Scalar(UInt32(unit)), let first = scalar.properties.lowercaseMapping.unicodeScalars.first,
              first.value <= 0xFFFF else { return unit }
        return UInt16(first.value)
    }
}
