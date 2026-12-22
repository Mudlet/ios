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

    /// text with each line that the selection from start to end is on a step deeper, and the selection as it then is:
    /// from the start of its first line where it began there. An empty selection gets the step where it is.
    public static func indent(_ text: String, from start: Int, to end: Int) -> (text: String, selected: Range<Int>) {
        let units = Array(text.utf16)
        let from = clamp(min(start, end), units.count)
        let to = clamp(max(start, end), units.count)
        let step = indent.utf16.count
        if from == to {
            return (insert(indent, in: text, from: from, to: from).text, (from + step)..<(from + step))
        }
        let all = lineStarts(units)
        let first = all.last { $0 <= from } ?? 0
        // A selection that ends at a line's start has none of that line
        let starts = all.filter { $0 >= first && $0 < to }
        var deeper = units
        for at in starts.reversed() { deeper.insert(contentsOf: Array(indent.utf16), at: at) }
        return (string(deeper), (from == first ? from : from + step)..<(to + step * starts.count))
    }

    /// Where line, from 1, starts in text; the last line's start for a line past it
    public static func lineStart(_ text: String, line: Int) -> Int {
        let starts = lineStarts(Array(text.utf16))
        return starts[clamp(line - 1, starts.count - 1)]
    }

    /// How many lines text has, as Lua counts them: one more than its line breaks
    public static func lineCount(_ text: String) -> Int { lineStarts(Array(text.utf16)).count }

    // Where each line starts, as Lua's lexer has it (llex.c's inclinenumber): after a \n or a \r, as pasted code can
    // have, or after the two together, whichever comes first
    private static func lineStarts(_ units: [UInt16]) -> [Int] {
        var starts = [0]
        var at = 0
        while at < units.count {
            let unit = units[at]
            at += 1
            guard unit == newLine || unit == carriageReturn else { continue }
            if at < units.count, units[at] == newLine || units[at] == carriageReturn, units[at] != unit { at += 1 }
            starts.append(at)
        }
        return starts
    }

    /// edit with each line break, whichever of Lua's it is, as a \n alone, and its cursor on the line it was on
    public static func plainBreaks(_ edit: LuaEdit) -> LuaEdit {
        let units = Array(edit.text.utf16)
        guard units.contains(carriageReturn) else { return edit }
        var plain: [UInt16] = []
        var cursor: Int?
        var at = 0
        while at < units.count {
            let unit = units[at]
            let breaks = unit == newLine || unit == carriageReturn
            let pair = breaks && at + 1 < units.count && units[at + 1] == (unit == newLine ? carriageReturn : newLine)
            // Between a pair is before its line break
            if cursor == nil, edit.cursor < at + (pair ? 2 : 1) { cursor = plain.count }
            plain.append(breaks ? newLine : unit)
            at += pair ? 2 : 1
        }
        return LuaEdit(string(plain), cursor: cursor ?? plain.count)
    }

    /// text with Return pressed over what is selected, from start to end: a line more than without the selection, as deep
    /// as autoIndent has it. Every line break is then a \n alone, as beside a \r the new one would be one break with it.
    public static func pressReturn(in text: String, from start: Int, to end: Int) -> LuaEdit {
        let units = Array(text.utf16)
        let from = clamp(min(start, end), units.count)
        let to = clamp(max(start, end), units.count)
        var before = plainBreaks(LuaEdit(text, cursor: from))
        if from != to {
            // Each side by itself: a \r before the selection and a \n after it are two breaks, not one
            let kept = plainBreaks(LuaEdit(string(units[..<from]), cursor: from))
            let rest = plainBreaks(LuaEdit(string(units[to...]), cursor: 0))
            before = LuaEdit(kept.text + rest.text, cursor: kept.cursor)
        }
        let after = insert("\n", in: before.text, from: before.cursor, to: before.cursor)
        return autoIndent(before: before.text, after: after)
    }

    /// Whether the \r at position ends no line, as it goes with the \n before it: Lua takes the two as one break, where
    /// a text view, which knows only \r\n, breaks at each
    public static func returnEndsNoLine(_ text: NSString, at position: Int) -> Bool {
        func breaks(_ at: Int) -> Bool { [newLine, carriageReturn].contains(text.character(at: at)) }
        guard position > 0, text.character(at: position) == carriageReturn, text.character(at: position - 1) == newLine
        else { return false }
        var at = position - 1
        while at > 0, breaks(at - 1) { at -= 1 }
        while at < position - 1 {
            at += text.character(at: at) != text.character(at: at + 1) ? 2 : 1
        }
        return at == position - 1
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
    private static let carriageReturn = UInt16(UInt8(ascii: "\r"))

    private static func clamp(_ value: Int, _ count: Int) -> Int { min(max(value, 0), count) }

    private static func string<C: Collection>(_ units: C) -> String where C.Element == UInt16 {
        String(decoding: Array(units), as: UTF16.self)
    }
}
