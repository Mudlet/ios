// The search bar's state, apart from the bar: Android's ui/game/ConsoleSearch.kt.

/// A search of the main console's scrollback, as desktop's search bar does it: case ignored, the first search up from
/// the bottom, and each next one up or down from the line the last one found
public struct ConsoleSearch: Sendable, Hashable {
    public private(set) var query = ""
    /// The line the last search found, numbered as the session numbers lines; nil before one
    public private(set) var found: Int?
    /// The last search found nothing more that way
    public private(set) var exhausted = false

    public init(query: String = "") {
        self.query = query
    }

    public mutating func queryChanged(_ text: String) {
        query = text
        found = nil
        exhausted = false
    }

    /// Finds the next line holding the query, up (older) or down (newer), among texts, the last of linesAdded
    public mutating func step(_ texts: [String], linesAdded: Int, up: Bool) {
        let firstLine = linesAdded - texts.count
        // A found line since dropped from the scrollback is above all of it
        let from = found.map { min(max($0 - firstLine, -1), texts.count) } ?? texts.count
        let at = ScrollbackSearch.nextMatchingLine(texts, query: query, from: from, up: up)
        exhausted = at == nil
        if let at {
            found = firstLine + at
        }
    }

    /// How many of texts hold the query, which the bar says once typing pauses
    public func matchingLines(_ texts: [String]) -> Int {
        texts.count { !ScrollbackSearch.matchStarts($0, query: query).isEmpty }
    }
}
