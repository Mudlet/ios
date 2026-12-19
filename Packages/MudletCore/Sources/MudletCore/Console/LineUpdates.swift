/// Lines a script changes after they were shown
public enum LineUpdates {
    /// Puts each of updates, in order, in place of the line of its lineId in lines, as lineIdOf gives a line's lineId
    /// (0 for one that has none, such as the app's own), and updated makes the line anew. Only the lines from index from
    /// on are looked at: those before it came from an earlier engine instance, which counted its lineIds from 1 as well.
    /// A deleted line keeps its place, as updated makes it, since a line's number is its place. An update for a line no
    /// longer held changes nothing.
    public static func applyLineUpdates<T>(_ lines: inout [T], from: Int, updates: [LineUpdated], lineIdOf: (T) -> Int64, updated: (T, LineUpdated) -> T) {
        if updates.isEmpty { return }
        // From the newest line back, as a script edits the lines it has just been given: stopping once each update's
        // line is found keeps an edit from taking longer the longer the scrollback. The newest line of an id wins.
        var wanted = Set(updates.lazy.map(\.lineId).filter { $0 > 0 })
        var at: [Int64: Int] = [:]
        var i = lines.count - 1
        while i >= max(from, 0) && !wanted.isEmpty {
            let lineId = lineIdOf(lines[i])
            if lineId > 0 && wanted.remove(lineId) != nil { at[lineId] = i }
            i -= 1
        }
        for update in updates {
            guard let i = at[update.lineId] else { continue }
            lines[i] = updated(lines[i], update)
        }
    }

    /// applyLineUpdates over the main console's lines, each made anew by ConsoleLine.updated
    public static func applyLineUpdates(_ lines: inout [ConsoleLine], from: Int, updates: [LineUpdated]) {
        applyLineUpdates(&lines, from: from, updates: updates, lineIdOf: \.lineId) { $0.updated($1) }
    }
}
