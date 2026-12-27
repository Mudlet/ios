/// Ten of a console's lines by their ids, some of them perhaps gone: 0 to 9, 10 to 19 and so on, so that a page keeps
/// its lines as others come and go. A lazy stack goes through all its items each time one comes, however few it shows,
/// so the console gives it the pages of a long game's lines and not the lines.
public struct LinePage: Hashable, Identifiable, Sendable {
    public static let size = 10

    public let number: Int

    public init(number: Int) {
        self.number = number
    }

    /// The page the line is on
    public init(of line: Int) {
        number = line / Self.size
    }

    public var id: Self { self }

    /// Where the page's lines are among a console's, whose `ids` are in order; empty once all of them are gone
    public func places<IDs: RandomAccessCollection<Int>>(in ids: IDs) -> Range<Int> where IDs.Index == Int {
        ids.place(of: number * Self.size)..<ids.place(of: (number + 1) * Self.size)
    }

    /// The pages of a console's lines, whose `ids` are in order, in three parts: those before the lines at `whole`, those
    /// with one of them, and those after
    public static func parts<IDs: RandomAccessCollection<Int>>(
        of ids: IDs, whole: Range<Int>
    ) -> (older: Range<Int>, whole: Range<Int>, newer: Range<Int>) where IDs.Index == Int {
        guard let first = ids.first.map(LinePage.init(of:)), let last = ids.last.map(LinePage.init(of:)) else {
            return (0..<0, 0..<0, 0..<0)
        }
        let end = last.number + 1
        // None of the whole lines is left: the older ones and the newer keep their part
        guard !whole.isEmpty else {
            let at = whole.lowerBound < ids.endIndex ? LinePage(of: ids[whole.lowerBound]).number : end
            return (first.number..<at, at..<at, at..<end)
        }
        let from = LinePage(of: ids[whole.lowerBound]).number
        let to = LinePage(of: ids[whole.upperBound - 1]).number + 1
        return (first.number..<from, from..<to, to..<end)
    }
}

extension RandomAccessCollection where Element == Int, Index == Int {
    /// The place of the first with this id or a later one, where the ids are in order
    public func place(of id: Int) -> Int {
        var low = startIndex
        var high = endIndex
        while low < high {
            let middle = (low + high) / 2
            if self[middle] < id { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
