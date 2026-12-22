/// Which of a console's lines are laid out whole: its newest, from `batch` to two batches of them, where the older are
/// laid out only as they come into view. A lazy stack guesses the height of the lines it has not laid out, and a
/// scroll to a guessed end stops short of the newest line or past it, in empty space.
///
/// By the lines' ids, each its line's place among all the console has had.
public struct WholeLines {
    /// How many lines come before the oldest whole ones are let go: laying one out the other way makes its view again,
    /// so they go a few at a time
    nonisolated(unsafe) public static var batch = 100
    /// The most lines whole while the player is scrolled back
    public static let most = 1000

    /// The first whole line's id
    public private(set) var from = 0

    public init() {}

    /// The new first whole line, once a console has had `added` lines. While the player is scrolled back, `following`
    /// false, it stays, as the lines being read would move with it, until there are more than `most`
    public mutating func update(added: Int, following: Bool) {
        // Fewer than there were: another game's lines
        if following || added - from > Self.most || added < from {
            from = max((added / Self.batch - 1) * Self.batch, 0)
        }
    }

    /// Where the whole lines start among `ids`, in order, some of them perhaps gone
    public func start(in ids: some BidirectionalCollection<Int>) -> Int {
        var start = ids.count
        for id in ids.reversed() {
            guard id >= from else { break }
            start -= 1
        }
        return start
    }
}
