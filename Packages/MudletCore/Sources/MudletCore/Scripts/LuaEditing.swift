import Foundation

// The Lua field's edits, apart from the field: Android's ui/scripts/LuaEditing.kt. Positions in the text count UTF-16
// code units, as the contract's do, and the field turns them into its own.

/// The Lua field's text with the cursor in it, as an edit leaves them
public struct LuaEdit: Sendable, Hashable {
    public var text: String
    public var cursor: Int

    public init(_ text: String, cursor: Int) {
        self.text = text
        self.cursor = cursor
    }
}

/// One of Mudlet's Lua functions, as its function list has it: its signature is how it is called, such as
/// `send(command, [echo])`
public struct LuaFunction: Sendable, Hashable {
    public var name: String
    public var signature: String

    public init(_ name: String, signature: String) {
        self.name = name
        self.signature = signature
    }
}

public enum LuaEditing {
    /// One step of indentation, as Mudlet's own Lua is written
    public static let indent = "  "
    /// The fewest characters of a name typed before completions are offered
    public static let completionMinPrefix = 2
    /// The most completions offered at once
    public static let completionMax = 8
    /// Where a snippet leaves the cursor
    public static let snippetCursor: Character = "|"

    /// Mudlet's function list (`functions`: each function's name with how it is called, as Mudlet's
    /// lua-function-list.json has it), by name; empty for data that is no such list
    public static func functions(json: Data) -> [LuaFunction] {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
            let list = root["functions"] as? [String: Any]
        else { return [] }
        return list.map { LuaFunction($0.key, signature: $0.value as? String ?? "") }
            // Lower case first between names that differ only in case, so that the order is the same on each read
            .sorted { ($0.name.lowercased(), $1.name) < ($1.name.lowercased(), $0.name) }
    }

    /// text with inserted in place of what is selected, from start to end, and the cursor after it
    public static func insert(_ inserted: String, in text: String, from start: Int, to end: Int) -> LuaEdit {
        let units = Array(text.utf16)
        let from = clamp(min(start, end), units.count)
        let to = clamp(max(start, end), units.count)
        let result = units[..<from] + Array(inserted.utf16) + units[to...]
        return LuaEdit(string(result), cursor: from + inserted.utf16.count)
    }

    /// after as the editor is to show it once the player has typed it over before: a new line starts where the line
    /// above it does, a step deeper under a line that opens a block (then, do, else, repeat, a function heading, { or
    /// (). Any other edit is left as it is.
    public static func autoIndent(before: String, after: LuaEdit) -> LuaEdit {
        let units = Array(after.text.utf16)
        let at = after.cursor - 1
        guard at >= 0, at < units.count, units.count == before.utf16.count + 1, units[at] == newLine,
            Array(units[..<at] + units[(at + 1)...]) == Array(before.utf16)
        else { return after }
        let lineStart = (units[..<at].lastIndex(of: newLine) ?? -1) + 1
        let line = string(units[lineStart..<at])
        let leading = String(line.prefix { $0 == " " || $0 == "\t" })
        // What ends a line that opens a block, whose next line goes a step deeper
        let opensBlock = try! NSRegularExpression(
            pattern: #"(\b(then|do|else|repeat)|\bfunction\b[^)]*\)|[{(])\s*(--.*)?$"#)
        let deeper = opensBlock.firstMatch(in: line, range: NSRange(location: 0, length: line.utf16.count)) != nil
        return insert(leading + (deeper ? indent : ""), in: after.text, from: after.cursor, to: after.cursor)
    }

    /// Where the cursor is once the player has typed into before to make after, given seen, the field's text and
    /// cursor as last seen together: the field may tell its new text before or after its new cursor. Without seen,
    /// past where the two first differ, which is too far for a unit typed just before the same unit, as Return is at
    /// the end of any line but the last.
    public static func typedCursor(before: String, after: String, seen: LuaEdit?) -> Int {
        let old = Array(before.utf16)
        let new = Array(after.utf16)
        let typed = max(new.count - old.count, 0)
        func typedAt(_ at: Int) -> Bool {
            at >= 0 && at <= old.count && new[..<at].elementsEqual(old[..<at])
                && new[(at + typed)...].elementsEqual(old[at...])
        }
        if let seen {
            if seen.text == after && typedAt(seen.cursor - typed) { return seen.cursor }
            if seen.text == before && typedAt(seen.cursor) { return seen.cursor + typed }
        }
        return zip(old, new).prefix { $0 == $1 }.count + typed
    }

    private static func inName(_ unit: UInt16) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return scalar == "_" || scalar == "." || scalar == ":" || CharacterSet.alphanumerics.contains(scalar)
    }

    /// The name being typed at cursor, to complete: what of a name, with its dots and colon, ends there, or nil when
    /// that is shorter than completionMinPrefix, starts with a digit, or the name goes on past the cursor
    public static func completionPrefix(_ text: String, cursor: Int) -> String? {
        let units = Array(text.utf16)
        guard cursor >= 0, cursor <= units.count else { return nil }
        if cursor < units.count && inName(units[cursor]) { return nil }
        var start = cursor
        while start > 0 && inName(units[start - 1]) { start -= 1 }
        let prefix = string(units[start..<cursor])
        guard prefix.utf16.count >= completionMinPrefix, let first = prefix.first, !first.isNumber else { return nil }
        return prefix
    }

    /// The functions to offer for prefix, at most completionMax: those whose name starts with it as typed first,
    /// then those that do whatever the case, each group by name; none for a name typed in full
    public static func completions(_ prefix: String, functions: [LuaFunction]) -> [LuaFunction] {
        let lower = prefix.lowercased()
        let candidates = functions.filter { $0.name.lowercased().hasPrefix(lower) && $0.name != prefix }
        let sameCase = candidates.filter { $0.name.hasPrefix(prefix) }
        let otherCase = candidates.filter { !$0.name.hasPrefix(prefix) }
        return Array((sameCase + otherCase).prefix(completionMax))
    }

    /// text with the name typed at cursor completed to function, and an open bracket for its arguments
    public static func complete(_ text: String, cursor: Int, with function: LuaFunction) -> LuaEdit {
        let prefix = completionPrefix(text, cursor: cursor) ?? ""
        return insert(function.name + "(", in: text, from: cursor - prefix.utf16.count, to: cursor)
    }

    /// Where line, from 1, starts in text; the last line's start for a line past it
    public static func lineStart(_ text: String, line: Int) -> Int {
        let units = Array(text.utf16)
        var start = 0
        for _ in 0..<max(line - 1, 0) {
            guard let next = units[start...].firstIndex(of: newLine) else { return start }
            start = next + 1
        }
        return start
    }

    /// How many lines text has: one more than its line breaks
    public static func lineCount(_ text: String) -> Int {
        text.utf16.reduce(1) { $1 == newLine ? $0 + 1 : $0 }
    }

    /// The line, from 1, that position is on
    public static func line(_ text: String, at position: Int) -> Int {
        Array(text.utf16).prefix(clamp(position, text.utf16.count)).reduce(1) { $1 == newLine ? $0 + 1 : $0 }
    }

    /// text with snippet, a piece of Lua typed whole, in place of what is selected, from start to end: its first
    /// snippetCursor is where the cursor is left, after it where it has none, and each of its lines after the first
    /// starts as deep as the line it is typed on
    public static func insertSnippet(_ snippet: String, in text: String, from start: Int, to end: Int) -> LuaEdit {
        let units = Array(text.utf16)
        let from = clamp(min(start, end), units.count)
        let lineStart = (units[..<from].lastIndex(of: newLine) ?? -1) + 1
        let leading = String(string(units[lineStart..<from]).prefix { $0 == " " || $0 == "\t" })
        let lines = snippet.replacingOccurrences(of: "\n", with: "\n" + leading)
        guard let mark = lines.firstIndex(of: snippetCursor) else {
            return insert(lines, in: text, from: start, to: end)
        }
        let offset = lines.utf16.distance(from: lines.startIndex, to: mark)
        var without = lines
        without.remove(at: mark)
        var edit = insert(without, in: text, from: start, to: end)
        edit.cursor = from + offset
        return edit
    }

    private static let newLine = UInt16(UInt8(ascii: "\n"))

    private static func clamp(_ value: Int, _ count: Int) -> Int { min(max(value, 0), count) }

    private static func string<C: Collection>(_ units: C) -> String where C.Element == UInt16 {
        String(decoding: Array(units), as: UTF16.self)
    }
}
