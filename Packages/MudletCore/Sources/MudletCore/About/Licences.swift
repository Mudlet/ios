import Foundation

/// Where in the licences list a component is shown: the About screen has a heading for each. Android's groups, with
/// iOS's own in place of Android's.
public enum LicenceGroup: String, Sendable, CaseIterable, Comparable {
    case app, native, qt, ios

    public static func < (a: Self, b: Self) -> Bool {
        (allCases.firstIndex(of: a) ?? 0) < (allCases.firstIndex(of: b) ?? 0)
    }
}

/// Something the app bundles, under `licence`, an SPDX expression; `texts` are the licence texts to show for it, by
/// their SPDX identifiers, which name their files.
public struct LicensedComponent: Sendable, Hashable, Identifiable {
    public var id: String
    public var group: LicenceGroup
    public var name: String
    public var version: String
    public var licence: String
    public var texts: [String]
    public var copyright: String
    public var url: String
    public var source: String
}

/// The licences of what the app bundles, from JSON files in Android's format (Android's `docs/licences.md`): each has
/// `components`, with `id`, `name`, `licence`, and optionally `group`, `version`, `texts`, `copyright`, `url` and
/// `source`.
public enum Licences {
    public struct Malformed: Error, Sendable, Hashable, CustomStringConvertible {
        public var description: String

        public init(description: String) {
            self.description = description
        }
    }

    /// The identifiers an SPDX expression names, which are also the names of their texts: "MIT AND (A OR B)" is MIT,
    /// A, B.
    public static func licenceIds(_ expression: String) -> [String] {
        var ids: [String] = []
        var word = ""
        for character in expression + " " {
            if character.isASCII && (character.isLetter || character.isNumber || ".+-".contains(character)) {
                word.append(character)
            } else {
                if !word.isEmpty && !["AND", "OR", "WITH"].contains(word) && !ids.contains(word) {
                    ids.append(word)
                }
                word = ""
            }
        }
        return ids
    }

    /// The components of every file, a group given by the file's name or else the component's own, in group order and
    /// by name within a group. Throws on a component that lacks an id, a name, a licence or a group it can be put in,
    /// and on an id listed twice, which the screen's rows are told apart by.
    public static func parse(_ files: [(group: LicenceGroup?, json: Data)]) throws(Malformed) -> [LicensedComponent] {
        var all: [LicensedComponent] = []
        for file in files {
            let root: Any
            do {
                root = try JSONSerialization.jsonObject(with: file.json)
            } catch {
                throw Malformed(description: "not JSON: \(error)")
            }
            guard let components = (root as? [String: Any])?["components"] as? [[String: Any]] else {
                throw Malformed(description: "no components")
            }
            for object in components {
                let next = try component(object, group: file.group)
                guard !all.contains(where: { $0.id == next.id }) else {
                    throw Malformed(description: "\(next.id) is listed twice")
                }
                all.append(next)
            }
        }
        return all.sorted {
            $0.group != $1.group
                ? $0.group < $1.group
                : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private static func component(_ o: [String: Any], group: LicenceGroup?) throws(Malformed) -> LicensedComponent {
        func text(_ key: String) -> String { o[key] as? String ?? "" }
        let id = text("id")
        guard !id.isEmpty, !text("name").isEmpty else {
            throw Malformed(description: "a component lacks an id or name")
        }
        guard !text("licence").allSatisfy(\.isWhitespace) else { throw Malformed(description: "\(id) has no licence") }
        guard let group = group ?? LicenceGroup(rawValue: text("group").lowercased()) else {
            throw Malformed(description: "\(id) has no group")
        }
        var texts = licenceIds(text("licence"))
        for extra in o["texts"] as? [String] ?? [] where !texts.contains(extra) {
            texts.append(extra)
        }
        return LicensedComponent(
            id: id, group: group, name: text("name"), version: text("version"), licence: text("licence"), texts: texts,
            copyright: text("copyright"), url: text("url"), source: text("source"))
    }

    /// A licence text's paragraphs: its blank-line-separated blocks, each with its hard line breaks joined, to wrap to
    /// the screen.
    public static func paragraphs(_ text: String) -> [String] {
        var paragraphs: [String] = []
        var block: [String] = []
        func end() {
            let joined = block.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !joined.isEmpty { paragraphs.append(joined) }
            block = []
        }
        for line in text.replacingOccurrences(of: "\r\n", with: "\n").split(
            separator: "\n", omittingEmptySubsequences: false)
        {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { end() } else { block.append(trimmed) }
        }
        end()
        return paragraphs
    }
}
