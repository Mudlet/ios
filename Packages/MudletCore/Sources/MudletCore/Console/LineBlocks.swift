/// Where a console's lines are in its text, down from its top, for a view that draws only those near what shows: in
/// blocks of `size` by their ids, each as high as it was when drawn or, never drawn, as its lines are taken to be.
///
/// The view is scrolled to a distance from the text's top, so what changes above the lines being read would move them.
/// `space`, the empty space above the first line, takes up such a change: it grows by the height of the oldest lines as
/// they go, and by what a block turns out to lack of its height, and is below 0 where a block is higher than thought.
/// `settle` takes it away again near the first line.
public struct LineBlocks {
    /// The oldest lines go `ScrollbackTrim.batch` at a time, in whole blocks
    public static let size = 10

    private struct Block {
        var height = 0.0
        /// The ids of the lines the height is of, some of them perhaps deleted by a script
        var lines: Range<Int>
    }

    /// The block of a line, by the line's id
    public static func block(of line: Int) -> Int { line / size }

    /// The ids a block's lines have
    public static func lines(of block: Int) -> Range<Int> { block * size..<(block + 1) * size }

    private var first = 0
    private var blocks: [Block] = []
    public private(set) var space = 0.0

    public init() {}
    nonisolated(unsafe) public static var asBefore = false

    /// The blocks there are
    public var ids: Range<Int> { first..<first + blocks.count }

    /// How far down the last block ends
    public var bottom: Double { top(of: ids.upperBound) }

    /// Follows a console's lines, whose ids are in order, as they come and the oldest go. height is what a line not
    /// drawn yet is taken to be. keepingPlace is false while the view is scrolled to each new line.
    public mutating func update<Lines: RandomAccessCollection>(
        _ lines: Lines, keepingPlace: Bool, height: (Lines.Element) -> Double
    ) where Lines.Element: Identifiable, Lines.Element.ID == Int, Lines.Index == Int {
        guard let oldest = lines.first?.id else {
            self = LineBlocks()
            return
        }
        // None that were are left, or there are older ones: the console was cleared, or shows another game's
        if blocks.last.map({ $0.lines.upperBound <= oldest }) ?? true || oldest < blocks[0].lines.lowerBound {
            self = LineBlocks()
            first = Self.block(of: oldest)
        }
        let gone = min(Self.block(of: oldest) - first, blocks.count)
        if gone > 0 {
            space += blocks[..<gone].reduce(0) { $0 + $1.height }
            blocks.removeFirst(gone)
            first += gone
        }
        if let block = blocks.first, block.lines.lowerBound < oldest {
            let left = block.height * Double(block.lines.upperBound - oldest) / Double(block.lines.count)
            space += block.height - left
            blocks[0] = Block(height: left, lines: oldest..<block.lines.upperBound)
        }
        if !keepingPlace { space = 0 }
        let counted = blocks.last?.lines.upperBound ?? oldest
        for line in lines[Self.place(of: counted, in: lines)...] {
            let block = Self.block(of: line.id)
            while ids.upperBound <= block {
                let start = max(Self.lines(of: ids.upperBound).lowerBound, oldest)
                blocks.append(Block(lines: start..<start))
            }
            blocks[blocks.count - 1].height += height(line)
            blocks[blocks.count - 1].lines = blocks[blocks.count - 1].lines.lowerBound..<line.id + 1
        }
    }

    /// The place in lines of the first with this id or a later one
    public static func place<Lines: RandomAccessCollection>(of id: Int, in lines: Lines) -> Int
    where Lines.Element: Identifiable, Lines.Element.ID == Int, Lines.Index == Int {
        var low = lines.startIndex
        var high = lines.endIndex
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].id < id { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// A block has been drawn this high. above is whether it is above what shows, which then stays where it is. Whether
    /// that changed `space`.
    public mutating func measured(_ block: Int, height: Double, above: Bool) -> Bool {
        guard ids.contains(block) else { return false }
        let more = height - blocks[block - first].height
        blocks[block - first].height = height
        guard above, more != 0 else { return false }
        space -= more
        return true
    }

    /// How far down a block begins; the last one's end for one after it
    public func top(of block: Int) -> Double { space + height(of: first..<block) }

    /// The height of these blocks together
    public func height(of blocks: Range<Int>) -> Double {
        let known = blocks.clamped(to: ids)
        return self.blocks[(known.lowerBound - first)..<(known.upperBound - first)].reduce(0) { $0 + $1.height }
    }

    /// How far down a line is, to within its block; nil if it is not there
    public func top(ofLine line: Int) -> Double? {
        let block = Self.block(of: line)
        guard ids.contains(block) else { return nil }
        let (lines, height) = (blocks[block - first].lines, blocks[block - first].height)
        guard !lines.isEmpty else { return top(of: block) }
        let above = min(max(line - lines.lowerBound, 0), lines.count)
        return top(of: block) + height * Double(above) / Double(lines.count)
    }

    /// The blocks between two heights down the text, or the nearest one to them
    public func ids(from: Double, to: Double) -> Range<Int> {
        guard !blocks.isEmpty else { return first..<first }
        var top = space
        var start: Int?
        for (index, block) in blocks.enumerated() {
            if start == nil, top + block.height > from { start = index }
            top += block.height
            if top >= to { return first + (start ?? index)..<first + index + 1 }
        }
        return first + (start ?? blocks.count - 1)..<ids.upperBound
    }

    /// Puts a line this far down, for heights all taken anew, as with another size of the text
    public mutating func put(line: Int, at height: Double) {
        guard let top = top(ofLine: line) else { return }
        space += height - top
    }

    /// Takes `space` away where what shows is within `near` of the first line, or above it, or once there is more than
    /// that of it, which a quick scroll would come to, or as much is missing, which one would end before: where to
    /// scroll to, which leaves the text where it is; nil where there is nothing to do. The view is `height` high and
    /// scrolls up to `start`, below 0 under a bar. A scroll that ended there is one to the first line if it was made
    /// `toStart`, or only less than half a view of the text is above.
    public mutating func settle(
        offset: Double, start: Double = 0, height: Double, near: Double, toStart: Bool = false
    ) -> Double? {
        // Far from the first line, not while the text that is left would end above the view's foot, or near it: the
        // text is laid out before it is scrolled, so the view would be moved to its end
        guard space != 0, offset - space < near || abs(space) > near && (Self.asBefore || offset + 2 * height <= bottom - max(space, 0))
        else { return nil }
        let there = offset <= start && (toStart || -space < height / 2) ? start : max(offset - space, start)
        space = 0
        return there
    }
}

/// How many rows of a console a line takes
public enum LineWrap {
    /// The rows of text in as many columns, after a time of `stamp` characters. A guess, as the text is not measured: a
    /// row ends at a space, a word longer than a row goes on over the next, and an East Asian character is two wide.
    public static func rows(_ text: String, columns: Int, stamp: Int = 0) -> Int {
        let columns = max(columns, 1)
        // At most as many units as bytes, and all a short line needs
        if stamp + text.utf8.count <= columns { return 1 }
        // By the bytes, as all the lines kept are gone through at each step of a pinch
        var text = text
        return text.withUTF8 { bytes in
            var rows = 1
            var used = stamp
            var word = 0
            func place() {
                if used > 0, used + word > columns {
                    rows += 1
                    used = 0
                }
                if word > columns {
                    rows += (word - 1) / columns
                    used = (word - 1) % columns + 1
                } else {
                    used += word
                }
                word = 0
            }
            for (index, byte) in bytes.enumerated() {
                switch byte {
                case 0x20:
                    place()
                    used += 1
                case ..<0x80, 0xC0..<0xE0:
                    word += 1
                case ..<0xC0:
                    // The rest of a character
                    continue
                case 0xE0..<0xF0:
                    // U+2E80 to U+D7FF, and U+F900 to U+FAFF: the second byte tells within E2 and EF
                    let next = index + 1 < bytes.count ? bytes[index + 1] : 0
                    let wide =
                        (0xE3...0xED).contains(byte) || byte == 0xE2 && next >= 0xBA
                        || byte == 0xEF && (0xA4..<0xAC).contains(next)
                    word += wide ? 2 : 1
                default:
                    word += 2
                }
            }
            place()
            return rows
        }
    }
}
