/// Which of a console's lines are laid out whole: its newest, from `batch` to two batches of them, where the others are
/// laid out only as they come into view. A lazy stack guesses the height of the lines it has not laid out, and a
/// scroll to a guessed end stops short of the newest line or past it, in empty space.
///
/// While the player is scrolled back the same lines stay whole, so that none being read has its view made again, and the
/// lines that come are not: the console is not scrolled to them.
public struct WholeLines {
    /// How many lines come before the oldest whole ones are let go: laying one out the other way makes its view again,
    /// so they go a few at a time
    public static let batch = 100

    /// The whole lines' ids: as places among the lines they would move as the oldest are dropped or a script deletes one
    private var whole: Range<Int>?

    public init() {}

    /// Where the whole lines are among a console's, whose `ids` are in order, some of them perhaps gone. `following` is
    /// whether the console is scrolled to each new line, false while the player is scrolled back. `rows` are those the
    /// view shows, which the whole lines fill by themselves.
    public mutating func among<IDs: RandomAccessCollection<Int>>(
        _ ids: IDs, following: Bool, filling rows: Int = 0
    ) -> Range<Int>
    where IDs.Index == Int {
        let batch = max(Self.batch, rows)
        guard let last = ids.last else {
            whole = nil
            return ids.startIndex..<ids.startIndex
        }
        // Fewer than there were: another game's lines
        if let kept = whole, kept.lowerBound > last { whole = nil }
        if following || whole == nil {
            var start = place(of: whole?.lowerBound ?? 0, in: ids)
            // Counted among the lines kept, not by their ids: a script that deletes many lines would leave few whole
            if !(batch..<2 * batch).contains(ids.endIndex - start) {
                start = max(ids.endIndex - batch, ids.startIndex)
            }
            whole = ids[start]..<last + 1
        }
        guard let whole else { return ids.startIndex..<ids.startIndex }
        return place(of: whole.lowerBound, in: ids)..<place(of: whole.upperBound, in: ids)
    }

    /// The place of the first line with this id or a later one
    private func place<IDs: RandomAccessCollection<Int>>(of id: Int, in ids: IDs) -> Int where IDs.Index == Int {
        var low = ids.startIndex
        var high = ids.endIndex
        while low < high {
            let middle = (low + high) / 2
            if ids[middle] < id { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
