/// Whole lines of a console selected by their numbers, from anchor, the line the selection began on, to extent, the
/// line it was taken to, above or below it. Numbers rather than places in the list, so it stays on its lines as new ones
/// come and the oldest are dropped.
public struct LineSelection: Sendable, Hashable {
    public var anchor: Int64
    public var extent: Int64

    public init(_ anchor: Int64, _ extent: Int64) {
        self.anchor = anchor
        self.extent = extent
    }

    public var first: Int64 { min(anchor, extent) }
    public var last: Int64 { max(anchor, extent) }

    public func contains(_ line: Int64) -> Bool { (first...last).contains(line) }

    /// The selection from the same line it began on to line
    public func extendTo(_ line: Int64) -> LineSelection { LineSelection(anchor, line) }

    /// The indices of the selected lines among count lines numbered from firstLine: those still kept, maybe none
    public func indicesIn(firstLine: Int64, count: Int) -> Range<Int> {
        let from = max(first - firstLine, 0)
        let to = min(last - firstLine, Int64(count) - 1)
        return from > to ? 0..<0 : Int(from)..<Int(to) + 1
    }

    /// The most characters, in UTF-16 units, a copy or share of lines takes. Android's limit, where the text goes to
    /// the clipboard or the share sheet in one binder transaction, whose 1 MB, shared with the app's other calls, a
    /// longer one would overflow; kept so that a selection copies on iOS what it copies on Android.
    public static let mostCopiedChars = 200_000

    /// The text a copy of selection gives, joined as desktop's copy joins lines (`TTextEdit::getSelectedText`): each
    /// line as line gives it at its index among count lines numbered from firstLine, a line feed between two and none
    /// after the last. A line that line gives nil for, one a script deleted, is left out, as desktop's buffer no longer
    /// has it. Nil when the text would be longer than most UTF-16 units.
    public static func copiedLines(_ selection: LineSelection, firstLine: Int64, count: Int, most: Int = mostCopiedChars, line: (Int) -> String?) -> String? {
        var text = ""
        var length = 0
        var joined = false
        for i in selection.indicesIn(firstLine: firstLine, count: count) {
            guard let read = line(i) else { continue }
            if joined {
                text += "\n"
                length += 1
            }
            text += read
            length += read.utf16.count
            joined = true
            if length > most { return nil }
        }
        return text
    }

    /// The selection of all count lines numbered from firstLine; nil when there are none
    public static func allLines(firstLine: Int64, count: Int) -> LineSelection? {
        count > 0 ? LineSelection(firstLine, firstLine + Int64(count) - 1) : nil
    }

    /// The items of the toolbar of selection among count lines numbered from firstLine, in their order: Select all
    /// unless every line is selected already, as the system's own text selection leaves it out, and Make a trigger
    /// only with oneTriggerLine, one line of the game's own text selected, which a trigger can be made from.
    public static func selectionItems(_ selection: LineSelection, firstLine: Int64, count: Int, oneTriggerLine: Bool) -> [SelectionItem] {
        var items: [SelectionItem] = [.copy, .share]
        if count > 0 && (selection.first > firstLine || selection.last < firstLine + Int64(count) - 1) { items.append(.selectAll) }
        items.append(.toCommandLine)
        if oneTriggerLine { items.append(.makeTrigger) }
        return items
    }

    /// The text the selection's "Put on command line" gives the one-line command line: its lines joined by spaces
    public static func commandLineText(_ copied: String) -> String {
        // By unit, not by Character: "\r\n" is one Character, whose "\n" is still replaced
        String(decoding: copied.utf16.map { $0 == 0x0A ? 0x20 : $0 }, as: UTF16.self)
    }

    /// Where the lines at selected are among the lines drawn, in index order, of a list height pixels high: from the
    /// top of the first to the bottom of the last, an end scrolled out of the list at that edge of it, so a selection
    /// scrolled out above is the list's top and one below its bottom. Nil with nothing selected or drawn.
    public static func selectedSpan(_ selected: Range<Int>, drawn: [DrawnLine], height: Int) -> ClosedRange<Int>? {
        guard let firstSelected = selected.first, let lastSelected = selected.last, !drawn.isEmpty else { return nil }
        // A line in view is drawn on each side of a line scrolled out, so that one's edge is past the list's
        let top = min(max(drawn.first { $0.index >= firstSelected }?.top ?? height, 0), height)
        let bottom = drawn.last { $0.index <= lastSelected }?.bottom ?? 0
        return top...min(max(bottom, top), height)
    }

    /// The index of the line drawn at y pixels from the top of a list of the lines drawn, in index order, past either
    /// end the nearest one; a line drawn with no height, one a script deleted, is never it. Nil with none drawn.
    public static func lineUnder(_ y: Int, drawn: [DrawnLine]) -> Int? {
        let shown = drawn.filter { $0.bottom > $0.top }
        return (shown.first { y < $0.bottom } ?? shown.last)?.index
    }

    /// How far to scroll a list height high, this frame, while a selection's handle is dragged y from its top: within
    /// edge of the top up, within it of the bottom down, faster nearer the edge and at most most; else not at all.
    public static func edgeScroll(y: Float, height: Float, edge: Float, most: Float) -> Float {
        if edge <= 0 { return 0 }
        if y < edge { return -most * min((edge - y) / edge, 1) }
        if y > height - edge { return most * min((y - (height - edge)) / edge, 1) }
        return 0
    }
}

/// What the toolbar of a selection of lines offers, before the apps that take text
public enum SelectionItem: Sendable, Hashable, CaseIterable {
    case copy, share, selectAll, toCommandLine, makeTrigger
}

/// A line of a list as drawn: its index in the list, and its top and bottom in pixels from the list's top
public struct DrawnLine: Sendable, Hashable {
    public var index: Int
    public var top: Int
    public var bottom: Int

    public init(_ index: Int, top: Int, bottom: Int) {
        self.index = index
        self.top = top
        self.bottom = bottom
    }
}
