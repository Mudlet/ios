extension WindowText {
    /// The ids of rows: each row's number in the console, which stays with it as the oldest rows drop off past
    /// recentRows, so that the rows in view stay put as new ones come
    public var rowIDs: Range<Int> { first..<(first + rows.count) }

    /// The row of rowIDs with that id
    public func row(_ id: Int) -> Row { rows[id - first] }

    /// The id of the newest row, for a console following its text to scroll to: it changes with each new row, also
    /// once the rows sent are capped at recentRows and their count stays the same; nil for no rows
    public var lastRowID: Int? { rows.isEmpty ? nil : first + rows.count - 1 }

    /// The row to keep at the top of a view scrolled back that had row there over rows from earlierFirst: the same
    /// row, by its number, while it is among rows, else the oldest left, as it dropped off past the rows sent; moved
    /// back as far as first did, should Mudlet have trimmed its oldest lines or the console been cleared, numbering
    /// the rest anew, give or take the rows that came
    public func rowKept(atTop row: Int, from earlierFirst: Int) -> Int {
        let moved = first < earlierFirst ? row + first - earlierFirst : row
        return min(max(moved, first), max(lastRowID ?? first, first))
    }

    /// The id of the row a script scrolled the console back to (its Console.scrolledBackTo), while it is among rows
    public func rowID(scrolledBackTo row: Int?) -> Int? {
        guard let row, row >= first, row < first + rows.count else { return nil }
        return row
    }
}

/// Whether a console's view follows its new rows, as Android's ScriptWindowsArea decides it: a scroll the player
/// starts stops it, and where the scroll ends decides whether it starts again; a script's scroll back stops it until
/// the script scrolls to the end
public struct ConsoleFollow: Sendable, Hashable {
    public private(set) var following = true
    /// Whether a scroll the player started has not yet ended
    public private(set) var scrolling = false
    /// Whether the view is to show the row a script scrolled back to, as it comes: since the script's scroll and not
    /// the player's
    public private(set) var showsScriptsRow = false

    public init() {}

    /// The player started a scroll of text drawn contentHeight tall: new rows are not followed until it ends, which
    /// decides it
    public mutating func playerScrollStarted(_ text: WindowText, contentHeight: Double) {
        following = false
        showsScriptsRow = false
        // A fling caught by a touch and dragged on goes on from where it started
        if !scrolling {
            lastAtStart = text.lastRowID
            heightAtStart = contentHeight
        }
        scrolling = true
    }

    /// A scroll the player made ended with the view's top at top over text drawn contentHeight tall: at the end of the
    /// rows, which counts the rows that came during the scroll as reached, or away from it. Within a point, as
    /// scrolling rounds
    public mutating func playerScrolled(_ text: WindowText, top: Double, visibleHeight: Double, contentHeight: Double) {
        // By the rows' numbers, as once capped as many rows go as come, or by the content's growth, as a row that came
        // may wrap, whichever is more
        let came = max((text.lastRowID ?? 0) - (lastAtStart ?? text.lastRowID ?? 0), 0)
        let rowHeight = text.rows.isEmpty ? 0 : contentHeight / Double(text.rows.count)
        let grown = contentHeight - (heightAtStart ?? contentHeight)
        following = top + visibleHeight >= contentHeight - max(Double(came) * rowHeight, grown) - 1
        lastAtStart = nil
        heightAtStart = nil
        scrolling = false
    }

    private var lastAtStart: Int?
    private var heightAtStart: Double?

    /// Where a script has a console scrolled back to (its Console.scrolledBackTo), with the first of the rows sent
    public struct ScriptScroll: Sendable, Hashable {
        public var row: Int?
        public var first: Int

        public init(row: Int?, first: Int) {
            self.row = row
            self.first = first
        }
    }

    /// The engine's scroll went from old to new, or is new as the view starts, for old equal to it: whether it was a
    /// script's, which scriptScrolled(backTo:) is then told of, rather than new rows alone. A view starting where the
    /// console follows its rows keeps what it was given
    public mutating func scriptScrolled(from old: ScriptScroll, to new: ScriptScroll) -> Bool {
        guard old == new ? new.row != nil : old.row != new.row else { return false }
        // Mudlet's trim of its oldest lines moves the row scrolled back to back by as many lines, and the rows sent by
        // as many less the rows that came; a clear numbers the rows from 0 again
        if let was = old.row, let row = new.row, new.first > 0, new.first < old.first,
            was - row >= old.first - new.first
        {
            return false
        }
        scriptScrolled(backTo: new.row)
        return true
    }

    /// A script scrolled the console back to a row, or for nil to the end
    public mutating func scriptScrolled(backTo row: Int?) {
        // Under the player's scroll, which comes after it
        showsScriptsRow = row != nil && !scrolling
        // To the end: the player's scroll under way, which stopped the following, decides as it ends
        if row != nil || !scrolling { following = row == nil }
    }

    /// The row to scroll to the bottom of as the text changes: the newest while following, else none, leaving the
    /// view where the player or the script put it
    public func target(in text: WindowText?) -> Int? { following ? text?.lastRowID : nil }
}

