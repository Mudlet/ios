import Foundation

/// What a stable release says is new: its version and the lines of its section, as the store shows them
public struct ReleaseNotes: Sendable, Hashable {
    public var version: String
    public var lines: [String]

    public init(version: String, lines: [String]) {
        self.version = version
        self.lines = lines
    }

    /// docs/release-notes.md, which the build copies into the app
    public static let asset = "release-notes.md"

    /// Each release's section of text, in the file's order (the newest first): the lines between its heading and the
    /// next "## ", without blank lines, as the release script cuts them for the store.
    public static func parse(_ text: String) -> [ReleaseNotes] {
        var releases: [ReleaseNotes] = []
        var version: String?
        var lines: [String] = []
        func end() {
            if let version { releases.append(ReleaseNotes(version: version, lines: lines)) }
            version = nil
            lines = []
        }
        for line in kotlinLines(text) {
            if line.utf16.starts(with: "## ".utf16) {
                end()
                version = headingVersion(line)
            } else if version != nil {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { lines.append(trimmed) }
            }
        }
        end()
        return releases
    }

    // The heading the release script takes a release's notes from, "## " and three numbers, which the file's "## x.y.z"
    // example is not: the regex ^## (\d+\.\d+\.\d+)\s*$, whose \d and \s are ASCII only, as in Java
    private static func headingVersion(_ line: String) -> String? {
        var units = Array(line.utf16.dropFirst(3))
        let space: Set<UInt16> = [0x20, 0x09, 0x0A, 0x0B, 0x0C, 0x0D]
        while let last = units.last, space.contains(last) { units.removeLast() }
        let numbers = units.split(separator: 0x2E, omittingEmptySubsequences: false)
        guard numbers.count == 3, numbers.allSatisfy({ !$0.isEmpty && $0.allSatisfy { (0x30...0x39).contains($0) } }) else { return nil }
        return String(decoding: units, as: UTF16.self)
    }
}

// Kotlin's lines(): split at \r\n, \n and \r alone
func kotlinLines(_ text: String) -> [String] {
    var lines: [String] = []
    var line: [UInt16] = []
    var afterCR = false
    for unit in text.utf16 {
        if unit == 0x0A && afterCR {
            afterCR = false
            continue
        }
        afterCR = unit == 0x0D
        if unit == 0x0A || unit == 0x0D {
            lines.append(String(decoding: line, as: UTF16.self))
            line = []
        } else {
            line.append(unit)
        }
    }
    lines.append(String(decoding: line, as: UTF16.self))
    return lines
}
