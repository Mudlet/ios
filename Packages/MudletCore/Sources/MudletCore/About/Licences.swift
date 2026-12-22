import Foundation

/// Where in the licences list a component is shown: the about screen has a heading for each
public enum LicenceGroup: String, Sendable, Hashable, CaseIterable, Comparable {
    case app
    case native
    case qt

    public static func < (a: LicenceGroup, b: LicenceGroup) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

/// Something the app bundles, under licence, an SPDX expression; texts are the licence texts to show for it, the first
/// named by the component's own id where its own file words the licence otherwise than the licence's text does
public struct Component: Sendable, Hashable {
    public var id: String
    public var group: LicenceGroup
    public var name: String
    public var version: String
    public var licence: String
    public var texts: [String]
    public var copyright: String
    public var url: String
    public var source: String

    public init(
        id: String, group: LicenceGroup, name: String, version: String = "", licence: String, texts: [String], copyright: String = "",
        url: String = "", source: String = ""
    ) {
        self.id = id
        self.group = group
        self.name = name
        self.version = version
        self.licence = licence
        self.texts = texts
        self.copyright = copyright
        self.url = url
        self.source = source
    }
}

/// A licence list with a component that lacks an id, a name, a group or a licence, or that is not JSON of components
public struct LicencesError: Error, Sendable, Hashable, CustomStringConvertible {
    public var description: String
}

/// The licences of what the app bundles, from the licences folder: notices.json, written by hand, with the native
/// libraries and the engine; qt-third-party.json, the code from others inside Qt. Each lists components.
public enum Licences {
    public static let dir = "licences"
    public static let files = ["notices.json", "qt-third-party.json"]
    private static let groupOfFile = ["qt-third-party.json": LicenceGroup.qt]

    /// The identifiers an SPDX expression names, which are also the names of their texts: "MIT AND (A OR B)" is MIT, A,
    /// B
    public static func licenceIds(_ expression: String) -> [String] {
        var ids: [String] = []
        var id = ""
        func end() {
            if !id.isEmpty && !["AND", "OR", "WITH"].contains(id) && !ids.contains(id) { ids.append(id) }
            id = ""
        }
        for scalar in expression.unicodeScalars {
            if scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar) || ".+-".unicodeScalars.contains(scalar)) {
                id.unicodeScalars.append(scalar)
            } else {
                end()
            }
        }
        end()
        return ids
    }

    /// The components of files (file name to its JSON), in group order, sorted by name within a group, ignoring case.
    /// Throws on a component that lacks an id, a name or a licence, as the repository's licence check would have.
    public static func parse(_ files: [String: String]) throws(LicencesError) -> [Component] {
        var components: [Component] = []
        for (file, json) in files {
            guard let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
                  let array = object["components"] as? [Any]
            else { throw LicencesError(description: "\(file) has no components") }
            for item in array {
                guard let item = item as? [String: Any] else { throw LicencesError(description: "\(file) has a component that is not an object") }
                components.append(try component(item, groupOfFile[file]))
            }
        }
        return components.sorted {
            if $0.group != $1.group { return $0.group < $1.group }
            let order = caseInsensitiveOrder($0.name, $1.name)
            return order != 0 ? order < 0 : $0.id < $1.id
        }
    }

    private static func component(_ o: [String: Any], _ group: LicenceGroup?) throws(LicencesError) -> Component {
        func string(_ key: String) throws(LicencesError) -> String {
            guard let value = o[key] as? String else { throw LicencesError(description: "\(o["id"] as? String ?? "") has no \(key)") }
            return value
        }
        let licence = try string("licence")
        if licence.allSatisfy(\.isWhitespace) { throw LicencesError(description: "\(o["id"] as? String ?? "") has no licence") }
        var extra: [String] = []
        if let texts = o["texts"] as? [Any] {
            for text in texts {
                guard let text = text as? String else { throw LicencesError(description: "\(o["id"] as? String ?? "") has a text that is no name") }
                extra.append(text)
            }
        }
        let resolved: LicenceGroup
        if let group {
            resolved = group
        } else if let named = LicenceGroup(rawValue: try string("group").lowercased()) {
            resolved = named
        } else {
            throw LicencesError(description: "\(o["id"] as? String ?? "") has a group there is no heading for")
        }
        var texts: [String] = []
        let own = o["ownText"] as? Bool == true
        for text in (own ? [try string("id")] : licenceIds(licence)) + extra where !texts.contains(text) { texts.append(text) }
        return Component(
            id: try string("id"), group: resolved, name: try string("name"), version: o["version"] as? String ?? "", licence: licence,
            texts: texts, copyright: o["copyright"] as? String ?? "", url: o["url"] as? String ?? "", source: o["source"] as? String ?? ""
        )
    }

    // Java's String.CASE_INSENSITIVE_ORDER: UTF-16 unit by unit, each upper-cased and then lower-cased on its own
    private static func caseInsensitiveOrder(_ a: String, _ b: String) -> Int {
        func folded(_ unit: UInt16) -> UInt32 {
            guard let scalar = Unicode.Scalar(unit) else { return UInt32(unit) }
            let upper = scalar.properties.uppercaseMapping.unicodeScalars
            let up = upper.count == 1 ? upper.first! : scalar
            let lower = up.properties.lowercaseMapping.unicodeScalars
            return (lower.count == 1 ? lower.first! : up).value
        }
        for (x, y) in zip(a.utf16, b.utf16) where x != y {
            let (fx, fy) = (folded(x), folded(y))
            if fx != fy { return fx < fy ? -1 : 1 }
        }
        return a.utf16.count - b.utf16.count
    }

    public static func textPath(_ id: String) -> String { "\(dir)/texts/\(id).txt" }

    /// A licence text's paragraphs: its blank-line-separated blocks, each with its hard line breaks joined, to wrap to
    /// the screen
    public static func paragraphs(_ text: String) -> [String] {
        // Blocks end at a line of nothing but spaces and tabs between two \n; a lone \r breaks a line within a block
        var blocks: [[String]] = [[]]
        for piece in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            if piece.unicodeScalars.allSatisfy({ $0 == " " || $0 == "\t" }) {
                blocks.append([])
            } else {
                blocks[blocks.count - 1] += kotlinLines(String(piece))
            }
        }
        return blocks.map { block in
            block.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
    }
}
