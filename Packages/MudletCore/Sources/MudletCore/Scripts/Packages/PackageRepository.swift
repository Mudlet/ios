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

/// Mudlet's package repository as desktop's Package Manager (dlgPackageManager) and the mpkg package use it: the same
/// index, kept under the same name in the profile's folder, the same addresses, and the same rules for which installed
/// package is the repository's and when it has an update (Android's PackageRepository)
public enum PackageRepository {
    public static let indexFileName = "mpkg.packages.json"
    public static let indexURL = URL(
        string:
            "https://raw.githubusercontent.com/Mudlet/mudlet-package-repository/refs/heads/main/packages/mpkg.packages.json"
    )!
    private static let filesURL = "https://github.com/Mudlet/mudlet-package-repository/raw/refs/heads/main/packages/"
    private static let iconsURL = "https://github.com/Mudlet/mudlet-package-repository/raw/refs/heads/main/"

    /// The hosts a request or a redirect may go to: github.com answers for a file with a redirect to
    /// raw.githubusercontent.com
    public static let hosts: Set<String> = ["raw.githubusercontent.com", "github.com"]

    // Desktop's transfer timeouts
    public static let indexTimeout: TimeInterval = 20
    public static let packageTimeout: TimeInterval = 30
    public static let iconTimeout: TimeInterval = 10

    // Desktop has no limits; these are far above today's index (0.4 MB), packages and icons
    public static let maxIndexBytes = 16 * 1024 * 1024
    public static let maxPackageBytes = 256 * 1024 * 1024
    public static let maxIconBytes = 2 * 1024 * 1024

    static let maxRedirects = 5

    /// The index in the profile's folder, where desktop's Package Manager and mpkg keep it
    public static func indexFile(profileFolder: URL) -> URL {
        profileFolder.appendingPathComponent(indexFileName)
    }

    /// The packages of an index, or nil when it is not one: a JSON object with a `packages` array, which desktop also
    /// asks of a download, as a captive portal or a proxy can answer with a page of its own and a success status
    public static func parse(_ data: Data) -> [RepositoryPackage]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let packages = object["packages"] as? [Any]
        else { return nil }
        return packages.compactMap { item in
            guard let entry = item as? [String: Any] else { return nil }
            // As org.json's optString, which Android and the tests it shares go by: a number is read as its text
            func field(_ key: String) -> String {
                switch entry[key] {
                case let text as String: text
                case let number as NSNumber: number.stringValue
                default: ""
                }
            }
            let name = field("mpackage")
            if name.isEmpty { return nil }
            return RepositoryPackage(
                name: name, title: field("title"), author: field("author"), version: field("version"),
                description: field("description"), filename: field("filename"), icon: field("icon"))
        }
    }

    /// Where entry's file downloads from, or nil when the index names none, which desktop takes as not in the
    /// repository
    public static func fileURL(_ entry: RepositoryPackage) -> URL? {
        fileName(entry).flatMap { URL(string: filesURL + encode($0)) }
    }

    /// The name entry's file is saved under: the last part of what the index gives, as desktop's
    /// QFileInfo::fileName()
    public static func fileName(_ entry: RepositoryPackage) -> String? {
        let name = entry.filename.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        return name.isEmpty || name == "." || name == ".." ? nil : name
    }

    /// Where entry's icon downloads from, or nil for none
    public static func iconURL(_ entry: RepositoryPackage) -> URL? {
        if entry.icon.isEmpty { return nil }
        let path = entry.icon.split(separator: "/", omittingEmptySubsequences: false).map { encode(String($0)) }
        return URL(string: iconsURL + path.joined(separator: "/"))
    }

    /// text percent-encoded as Qt's QUrl::toPercentEncoding() does: all but letters, digits and `-._~`
    public static func encode(_ text: String) -> String {
        let hex = Array("0123456789ABCDEF")
        var encoded = ""
        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
                UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"),
                UInt8(ascii: "~"):
                encoded.unicodeScalars.append(Unicode.Scalar(byte))
            default:
                encoded += "%" + String(hex[Int(byte >> 4)]) + String(hex[Int(byte & 0xf)])
            }
        }
        return encoded
    }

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
            && newer(entry.version, than: installed.version)
    }

    /// Whether version is a later one than other, as Qt's QVersionNumber compares them
    public static func newer(_ version: String, than other: String) -> Bool {
        compareVersions(versionNumber(version), versionNumber(other)) > 0
    }

    /// The numbers QVersionNumber::fromString() reads from text: each run of digits, after any blanks and a plus sign,
    /// while a dot follows the last, up to the first that is not one or is over Int32.max ("3.0.1-live" is 3, 0, 1)
    public static func versionNumber(_ text: String) -> [Int] {
        let chars = Array(text.unicodeScalars)
        let blanks: Set<Unicode.Scalar> = [" ", "\t", "\n", "\u{0B}", "\u{0C}", "\r"]
        var segments: [Int] = []
        var at = 0
        while true {
            var digits = at
            while digits < chars.count, blanks.contains(chars[digits]) { digits += 1 }
            if digits < chars.count, chars[digits] == "+" { digits += 1 }
            var end = digits
            while end < chars.count, ("0"..."9").contains(chars[end]) { end += 1 }
            if end == digits { break }
            guard let value = Int(String(String.UnicodeScalarView(chars[digits..<end]))), value <= Int(Int32.max)
            else { break }
            segments.append(value)
            if end < chars.count, chars[end] == "." { at = end + 1 } else { break }
        }
        return segments
    }

    /// QVersionNumber::compare(): number by number, then the longer is the later, by its next number when that is
    /// not 0
    public static func compareVersions(_ a: [Int], _ b: [Int]) -> Int {
        let common = min(a.count, b.count)
        for i in 0..<common where a[i] != b[i] {
            return a[i] < b[i] ? -1 : 1
        }
        if a.count > common { return a[common] != 0 ? a[common].signum() : 1 }
        if b.count > common { return b[common] != 0 ? -b[common].signum() : -1 }
        return 0
    }

    /// Desktop's search, in every view: the name, title, description or author has text, whatever its case
    public static func found(_ text: String, name: String, title: String, description: String, author: String) -> Bool {
        guard !text.isEmpty else { return true }
        // Knuth-Morris-Pratt over the units folded: each field is read once, where a match tried from each of its units
        // afresh takes as long as the field's length times the search's
        let wanted = text.utf16.map(folded)
        var fallback = [0]
        // How much of wanted is matched after unit, with matched of it matched before
        func step(_ matched: Int, _ unit: UInt16) -> Int {
            var matched = matched
            while matched > 0 && unit != wanted[matched] { matched = fallback[matched - 1] }
            return unit == wanted[matched] ? matched + 1 : matched
        }
        for unit in wanted.dropFirst() { fallback.append(step(fallback[fallback.count - 1], unit)) }
        return [name, title, description, author].contains { field in
            var matched = 0
            for unit in field.utf16 {
                matched = step(matched, folded(unit))
                if matched == wanted.count { return true }
            }
            return false
        }
    }

    /// Desktop's list order: by name whatever its case, then upper case first
    public static func ordered(_ a: String, _ b: String) -> Bool {
        let byLetters = compareIgnoringCase(a, b)
        return byLetters != 0 ? byLetters < 0 : compareUnits(a, b) < 0
    }

    // Kotlin's compareTo(ignoreCase = true) and Char.equals(ignoreCase = true): each UTF-16 unit alone, upper cased,
    // then that lower cased, by Java's one-character mappings. Swift's lowercased() and .caseInsensitive map whole
    // strings, so İ would be i and a combining dot, and ß would match ss, which Android's list and search do not do
    private static func compareIgnoringCase(_ a: String, _ b: String) -> Int {
        var left = a.utf16.makeIterator()
        var right = b.utf16.makeIterator()
        while true {
            switch (left.next(), right.next()) {
            case (nil, nil): return 0
            case (nil, _): return -1
            case (_, nil): return 1
            case let (l?, r?):
                guard l != r else { continue }
                let (upperL, upperR) = (upper(l), upper(r))
                guard upperL != upperR else { continue }
                let (lowerL, lowerR) = (lower(upperL), lower(upperR))
                if lowerL != lowerR { return lowerL < lowerR ? -1 : 1 }
            }
        }
    }

    // Two units are the same whatever their case, as Kotlin's Char.equals(ignoreCase = true) has it (they are equal,
    // their upper cases are, or those upper cases' lower cases are), when these are
    private static func folded(_ unit: UInt16) -> UInt16 {
        lower(upper(unit))
    }

    // Java's Character.toUpperCase(char): a surrogate, or a letter whose upper case is more than one, stays as it is,
    // but for the Greek letters with an iota below, whose one-character upper case is the capital with it
    private static func upper(_ unit: UInt16) -> UInt16 {
        switch unit {
        // ASCII's own, without the Unicode tables, which make a string of each unit they map
        case u("a")...u("z"): return unit - 0x20
        case 0...0x7F: return unit
        case 0x1F80...0x1F87, 0x1F90...0x1F97, 0x1FA0...0x1FA7: return unit + 8
        case 0x1FB3, 0x1FC3, 0x1FF3: return unit + 9
        default: return oneCharacter(unit, \.uppercaseMapping)
        }
    }

    // Java's Character.toLowerCase(char): İ, whose lower case is i and a combining dot, is i alone
    private static func lower(_ unit: UInt16) -> UInt16 {
        switch unit {
        case u("A")...u("Z"): unit + 0x20
        case 0...0x7F: unit
        case 0x130: 0x69
        default: oneCharacter(unit, \.lowercaseMapping)
        }
    }

    private static func oneCharacter(_ unit: UInt16, _ mapping: KeyPath<Unicode.Scalar.Properties, String>) -> UInt16 {
        guard let scalar = Unicode.Scalar(unit) else { return unit }
        let mapped = Array(scalar.properties[keyPath: mapping].utf16)
        return mapped.count == 1 ? mapped[0] : unit
    }

    // QString's and Kotlin's order, by UTF-16 code unit, which Swift's own String order is not
    private static func compareUnits(_ a: String, _ b: String) -> Int {
        var left = a.utf16.makeIterator()
        var right = b.utf16.makeIterator()
        while true {
            switch (left.next(), right.next()) {
            case (nil, nil): return 0
            case (nil, _): return -1
            case (_, nil): return 1
            case let (l?, r?) where l != r: return l < r ? -1 : 1
            default: continue
            }
        }
    }

    /// Whether a request or a redirect may go to url: https to one of hosts, on its own port, with no user
    public static func allowed(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        return parts.scheme?.lowercased() == "https" && hosts.contains(parts.host?.lowercased() ?? "")
            && parts.user == nil && parts.password == nil && (parts.port == nil || parts.port == 443)
    }

    /// Copies file, which the engine cannot read where it is, into a folder of its own in downloads, under its own name,
    /// which Mudlet names an .xml package after; the copy's place
    public static func copyIn(_ file: URL, to downloads: URL) throws -> URL {
        let folder = downloads.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let copy = folder.appendingPathComponent(file.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: file, to: copy)
        } catch {
            // Nothing else removes it: only a file handed to the engine is let go once it answers
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return copy
    }

    /// Writes data to file whole or not at all, as desktop's QSaveFile does: a reader (mpkg, desktop after a transfer)
    /// sees the old index or the new one, never part of one
    public static func save(_ data: Data, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }
}
