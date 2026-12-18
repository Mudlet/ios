/// The saved form of a CommandSuggester, Android's own, so a profile's file is the same on either: UTF-8 text, one
/// record per line, fields separated by tabs, with backslash, tab, newline and carriage return escaped as `\\`, `\t`,
/// `\n` and `\r`:
///
/// ```
/// mudlet-suggest 1
/// h	<count>	<weight>	<weight time, epoch ms>	<command>
/// p	<previous command, normalised>
/// s	<previous-command key>	<next command, normalised>	<count>
/// l	<game line key>	<next command, normalised>	<count>
/// ```
///
/// A reader skips any line that does not parse, and reads nothing from a text whose first line is not the header, so
/// a damaged file loses only its damaged records.
enum SuggestCodec {
    static let header = "mudlet-suggest 1"

    enum Record: Hashable {
        case history(text: String, count: Int, weight: Double, weightAt: Int64)
        case previous(key: String)
        case sequence(key: String, next: String, count: Double)
        case line(key: String, next: String, count: Double)
    }

    static func write(history: [CommandSuggester.HistoryEntry], previous: String?, sequences: TransitionTable, lines: TransitionTable) -> String {
        var out = header + "\n"
        for entry in history {
            line(&out, "h", String(entry.count), String(entry.weight), String(entry.weightAt), entry.text)
        }
        if let previous { line(&out, "p", previous) }
        for (key, next, count) in sequences.entries() { line(&out, "s", key, next, String(count)) }
        for (key, next, count) in lines.entries() { line(&out, "l", key, next, String(count)) }
        return out
    }

    static func read(_ text: String, onRecord: (Record) -> Void) -> CommandSuggester.LoadResult {
        let lines = readLines(text)
        guard lines.first == header else { return CommandSuggester.LoadResult(recognised: false, skippedLines: 0) }
        var skipped = 0
        for line in lines.dropFirst() {
            if let record = parse(line) {
                onRecord(record)
            } else {
                skipped += 1
            }
        }
        return CommandSuggester.LoadResult(recognised: true, skippedLines: skipped)
    }

    /// The lines of text as Java's BufferedReader.readLine() gives them: ended by \n, \r or \r\n, and none after a
    /// last line end. Swift's own line splitting would also end a line at U+2028, U+0085 and the like, which a command
    /// may hold.
    static func readLines(_ text: String) -> [String] {
        var lines: [String] = []
        var current: [Unicode.Scalar] = []
        var afterCR = false
        var pending = false
        for scalar in text.unicodeScalars {
            if afterCR && scalar == "\n" {
                afterCR = false
                continue
            }
            afterCR = false
            if scalar == "\n" || scalar == "\r" {
                lines.append(String(String.UnicodeScalarView(current)))
                current.removeAll()
                pending = false
                afterCR = scalar == "\r"
            } else {
                current.append(scalar)
                pending = true
            }
        }
        if pending { lines.append(String(String.UnicodeScalarView(current))) }
        return lines
    }

    static func parse(_ line: String) -> Record? {
        var fields: [String] = []
        for raw in line.split(separator: "\t", omittingEmptySubsequences: false) {
            guard let field = unescape(String(raw)) else { return nil }
            fields.append(field)
        }
        switch fields.first {
        case "h":
            guard fields.count == 5,
                  let count = Int(fields[1]), count > 0,
                  let weight = Double(fields[2]), weight.isFinite, weight > 0,
                  let weightAt = Int64(fields[3]),
                  !TextUnits.isBlank(fields[4].units)
            else { return nil }
            return .history(text: fields[4], count: count, weight: weight, weightAt: weightAt)
        case "p":
            guard fields.count == 2, !TextUnits.isBlank(fields[1].units) else { return nil }
            return .previous(key: fields[1])
        case "s", "l":
            guard fields.count == 4, !fields[1].isEmpty, !fields[2].isEmpty, let count = Double(fields[3]), count.isFinite else { return nil }
            return fields[0] == "s" ? .sequence(key: fields[1], next: fields[2], count: count) : .line(key: fields[1], next: fields[2], count: count)
        default:
            return nil
        }
    }

    private static func line(_ out: inout String, _ fields: String...) {
        for (i, field) in fields.enumerated() {
            if i > 0 { out.append("\t") }
            escape(&out, field)
        }
        out.append("\n")
    }

    static func escape(_ out: inout String, _ field: String) {
        for scalar in field.unicodeScalars {
            switch scalar {
            case "\\": out.append("\\\\")
            case "\t": out.append("\\t")
            case "\n": out.append("\\n")
            case "\r": out.append("\\r")
            default: out.unicodeScalars.append(scalar)
            }
        }
    }

    /// nil for a dangling or unknown escape
    static func unescape(_ field: String) -> String? {
        guard field.unicodeScalars.contains("\\") else { return field }
        var out = String.UnicodeScalarView()
        var it = field.unicodeScalars.makeIterator()
        while let scalar = it.next() {
            guard scalar == "\\" else {
                out.append(scalar)
                continue
            }
            switch it.next() {
            case "\\": out.append("\\")
            case "t": out.append("\t")
            case "n": out.append("\n")
            case "r": out.append("\r")
            default: return nil
            }
        }
        return String(out)
    }
}
