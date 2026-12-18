/// Where the input line's up and down buttons have got to in the history, which is newest first: `position` is an
/// index into it, or -1 for the line being typed, which is kept in `draft` while an older one shows.
public struct HistoryPosition: Sendable, Hashable, Codable {
    public var position: Int
    public var draft: String

    public init(position: Int = -1, draft: String = "") {
        self.position = position
        self.draft = draft
    }

    public func canGoBack(_ history: [String]) -> Bool { position + 1 < history.count }
    public var canGoForward: Bool { position >= 0 }

    /// The line the field shows here
    public func shown(_ history: [String]) -> String { history.indices.contains(position) ? history[position] : draft }

    /// One line further back; `typed` is the field's text, kept as the draft when leaving the new line
    public func back(_ history: [String], typed: String) -> HistoryPosition {
        canGoBack(history) ? HistoryPosition(position: position + 1, draft: canGoForward ? draft : typed) : self
    }

    public func forward() -> HistoryPosition {
        canGoForward ? HistoryPosition(position: position - 1, draft: draft) : self
    }
}
