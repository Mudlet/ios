import Testing

@testable import MudletCore

/// Where the console's lines are, as far as it has drawn them, so that those being read stay where they are
struct LineBlocksTests {
    private struct Line: Identifiable {
        let id: Int
    }

    private var blocks = LineBlocks()

    private mutating func update(_ ids: some Sequence<Int>, keepingPlace: Bool = true, height: Double = 20) {
        blocks.update(ids.map { Line(id: $0) }, keepingPlace: keepingPlace) { _ in height }
    }

    @Test mutating func noLinesTakeNoRoom() {
        #expect(blocks.ids.isEmpty)
        #expect(blocks.bottom == 0)
        #expect(blocks.ids(from: 0, to: 100).isEmpty)
        #expect(blocks.top(ofLine: 0) == nil)
        update(0..<5)
        update([])
        #expect(blocks.bottom == 0)
    }

    @Test mutating func linesAreInBlocksAsTheyCome() {
        update(0..<7)
        #expect(blocks.ids == 0..<1)
        #expect(blocks.bottom == 140)
        update(0..<23)
        #expect(blocks.ids == 0..<3)
        #expect(blocks.height(of: 0..<1) == 200)
        #expect(blocks.height(of: 2..<3) == 60)
        #expect(blocks.top(of: 2) == 400)
        #expect(blocks.top(ofLine: 21) == 420)
        #expect(blocks.top(ofLine: 30) == nil)
    }

    @Test mutating func aConsoleOpenedOnAGameThatHasDroppedLinesStartsAtTheFirst() {
        update(5_035..<5_100)
        #expect(blocks.ids == 503..<510)
        #expect(blocks.space == 0)
        #expect(blocks.bottom == 65 * 20)
        #expect(blocks.top(ofLine: 5_037) == 40)
    }

    @Test mutating func aBlockIsAsHighAsItWasDrawn() {
        update(0..<30)
        let moved1 = blocks.measured(1, height: 260, above: false)
        #expect(!moved1)
        #expect(blocks.top(of: 2) == 460)
        #expect(blocks.space == 0)
        let moved2 = blocks.measured(7, height: 260, above: true)
        #expect(!moved2)
    }

    // It is drawn standing on its bottom edge, so what it takes more goes up
    @Test mutating func aBlockDrawnAboveWhatShowsMovesNothingBelow() {
        update(0..<30)
        let moved3 = blocks.measured(0, height: 230, above: true)
        #expect(moved3)
        #expect(blocks.space == -30)
        #expect(blocks.top(of: 1) == 200)
        let moved4 = blocks.measured(0, height: 150, above: true)
        #expect(moved4)
        #expect(blocks.space == 50)
        #expect(blocks.top(of: 1) == 200)
        let moved5 = blocks.measured(0, height: 150, above: true)
        #expect(!moved5)
    }

    @Test mutating func theOldestGoWithoutMovingTheRest() {
        update(0..<1000)
        _ = blocks.measured(3, height: 333, above: false)
        let top = blocks.top(of: 70)
        update(50..<1050)
        #expect(blocks.ids == 5..<105)
        #expect(blocks.space == 1133)
        #expect(blocks.top(of: 70) == top)
        #expect(blocks.bottom == 1050 * 20 + 133)
    }

    // The limit is the player's to set, and a script may have deleted lines
    @Test mutating func aBlockThatLosesSomeOfItsLinesMovesNothing() {
        update(0..<100)
        _ = blocks.measured(2, height: 300, above: false)
        let top = blocks.top(of: 3)
        update(24..<100)
        #expect(blocks.ids == 2..<10)
        #expect(blocks.height(of: 2..<3) == 180)
        #expect(blocks.top(of: 3) == top)
        #expect(blocks.top(ofLine: 24) == blocks.space)
        // As it is drawn without them
        let moved6 = blocks.measured(2, height: 170, above: true)
        #expect(moved6)
        #expect(blocks.top(of: 3) == top)
    }

    @Test mutating func aFollowedConsoleKeepsNoSpace() {
        update(0..<1000)
        update(50..<1050)
        #expect(blocks.space > 0)
        update(50..<1051, keepingPlace: false)
        #expect(blocks.space == 0)
        update(100..<1101, keepingPlace: false)
        #expect(blocks.space == 0)
        #expect(blocks.bottom == 1001 * 20)
    }

    @Test mutating func linesDeletedLeaveTheRestAsTheyWere() {
        update((0..<100).filter { !(30..<50).contains($0) })
        #expect(blocks.ids == 0..<10)
        #expect(blocks.height(of: 3..<5) == 0)
        #expect(blocks.bottom == 80 * 20)
        #expect(blocks.top(ofLine: 35) == 600)
        // The newest, whose number is not used again
        update(0..<99)
        update((0..<101).filter { $0 != 99 })
        #expect(blocks.ids == 0..<11)
    }

    @Test mutating func aClearedConsoleStartsAgain() {
        update(0..<1000)
        update(50..<1050)
        update(1050..<1055)
        #expect(blocks.ids == 105..<106)
        #expect(blocks.space == 0)
        #expect(blocks.bottom == 100)
        update(0..<40)
        #expect(blocks.ids == 0..<4)
        #expect(blocks.bottom == 800)
    }

    @Test mutating func theBlocksNearWhatShowsAreFound() {
        update(0..<100)
        #expect(blocks.ids(from: 0, to: 200) == 0..<1)
        #expect(blocks.ids(from: 199, to: 201) == 0..<2)
        #expect(blocks.ids(from: 200, to: 401) == 1..<3)
        #expect(blocks.ids(from: -500, to: -10) == 0..<1)
        #expect(blocks.ids(from: 1_950, to: 9_000) == 9..<10)
        #expect(blocks.ids(from: 5_000, to: 9_000) == 9..<10)
        #expect(blocks.ids(from: -500, to: 9_000) == 0..<10)
        update(50..<150)
        #expect(blocks.ids(from: 0, to: 1_100) == 5..<6)
    }

    @Test mutating func theSpaceGoesNearTheFirstLine() {
        update(0..<1000)
        let there7 = blocks.settle(offset: 0, height: 600, near: 2400)
        #expect(there7 == nil)
        update(50..<1050)
        let there8 = blocks.settle(offset: 9_000, height: 600, near: 2400)
        #expect(there8 == nil)
        #expect(blocks.space == 1000)
        let there9 = blocks.settle(offset: 3_300, height: 600, near: 2400)
        #expect(there9 == 2_300)
        #expect(blocks.space == 0)
        #expect(blocks.top(of: 5) == 0)
        let there10 = blocks.settle(offset: 2_300, height: 600, near: 2400)
        #expect(there10 == nil)
    }

    @Test mutating func theSpaceGoesFarFromTheFirstLineOnceThereIsMuch() {
        update(0..<1000)
        update(200..<1200)
        let there = blocks.settle(offset: 9_000, height: 600, near: 2400)
        #expect(there == 5_000)
        #expect(blocks.space == 0)
    }

    // Without it the text would end above the view's foot, and the view be moved to its end
    @Test mutating func theSpaceStaysWhileAsMuchOfTheTextIsNotBelow() {
        update(0..<1000)
        update(200..<1200)
        let there = blocks.settle(offset: 19_300, height: 600, near: 2400)
        #expect(there == nil)
        #expect(blocks.space == 4_000)
        update(200..<1220)
        let later = blocks.settle(offset: 19_300, height: 600, near: 2400)
        #expect(later == nil)
        update(200..<1230)
        let atLast = blocks.settle(offset: 19_300, height: 600, near: 2400)
        #expect(atLast == 15_300)
    }

    // As a block above turns out lower than it was taken to be
    @Test mutating func theSpaceStaysNearTheEndOfAShortTextUntilItShows() {
        update(0..<100)
        _ = blocks.measured(0, height: 140, above: true)
        #expect(blocks.space == 60)
        let nearTheEnd = blocks.settle(offset: 1_360, height: 600, near: 2400)
        #expect(nearTheEnd == nil)
        let shown = blocks.settle(offset: 20, height: 600, near: 2400)
        #expect(shown == 0)
        #expect(blocks.space == 0)
    }

    @Test mutating func aLineStaysWhereItIsAsAllTheHeightsAreTakenAnew() {
        update(0..<1000)
        let at = blocks.top(ofLine: 503)
        blocks = LineBlocks()
        blocks.update((0..<1000).map { Line(id: $0) }, keepingPlace: true) { _ in 50 }
        blocks.put(line: 503, at: at ?? 0)
        #expect(blocks.top(ofLine: 503) == at)
        let there = blocks.settle(offset: at ?? 0, height: 600, near: 2400)
        #expect(there == 25_150.0)
        #expect(blocks.top(ofLine: 503) == there)
    }

    @Test mutating func aScrollPastTheFirstLineEndsAtIt() {
        update(0..<1000)
        update(50..<1050)
        let there11 = blocks.settle(offset: 400, height: 600, near: 2400)
        #expect(there11 == 0)
        #expect(blocks.top(of: 5) == 0)
    }

    // A block higher than thought has the text begin above the top of what can be scrolled to
    @Test mutating func aScrollToTheTopIsToTheFirstLineIfThatIsNear() {
        update(0..<100)
        _ = blocks.measured(0, height: 240, above: true)
        let there12 = blocks.settle(offset: 0, height: 600, near: 2400)
        #expect(there12 == 0)
        _ = blocks.measured(0, height: 280, above: true)
        let there13 = blocks.settle(offset: 30, height: 600, near: 2400)
        #expect(there13 == 70)
        _ = blocks.measured(0, height: 700, above: true)
        let there14 = blocks.settle(offset: 0, height: 600, near: 2400)
        #expect(there14 == 420)
        _ = blocks.measured(0, height: 1120, above: true)
        let toStart = blocks.settle(offset: 0, height: 600, near: 2400, toStart: true)
        #expect(toStart == 0)
    }

    @Test mutating func underABarTheFirstLineIsBelowIt() {
        update(0..<1000)
        update(50..<1050)
        let there = blocks.settle(offset: 400, start: -100, height: 600, near: 2400)
        #expect(there == -100)
        _ = blocks.measured(5, height: 240, above: true)
        let again = blocks.settle(offset: -100, start: -100, height: 600, near: 2400)
        #expect(again == -100)
    }

    /// Reads back through a long fight, lines of all heights coming and going: what is read never moves by itself, and
    /// no line is passed over
    @Test(arguments: 0..<20)
    func theLinesReadStayWhereTheyAre(seed: UInt64) {
        var random = SplitMix(state: seed)
        let view = 600.0
        var blocks = LineBlocks()
        func rows(_ id: Int) -> Double { Double((id &* 7919) % 5 + 1) * 17 }
        func lines(_ ids: Range<Int>) -> [Line] { ids.map { Line(id: $0) } }
        var kept = 0..<2_000
        func update() { blocks.update(lines(kept), keepingPlace: true) { rows($0.id) * ($0.id % 3 == 0 ? 0.5 : 1.2) } }
        update()
        var drawn: Set<Int> = []
        /// Draws what is near, as the console does: each of those blocks takes the height its lines have
        func draw(at offset: Double) {
            let near = blocks.ids(from: offset - 2 * view, to: offset + 3 * view)
            for block in near where !drawn.contains(block) || block == near.lowerBound {
                let above = blocks.top(of: block + 1) <= offset
                let ids = LineBlocks.lines(of: block).clamped(to: kept)
                _ = blocks.measured(block, height: ids.reduce(0) { $0 + rows($1) }, above: above)
                drawn.insert(block)
            }
        }
        var offset = blocks.bottom - view
        draw(at: offset)
        var reading = blocks.ids(from: offset, to: offset + 1).lowerBound
        for _ in 0..<400 {
            let at = blocks.top(of: reading) - offset
            if Bool.random(using: &random) {
                kept = kept.lowerBound..<kept.upperBound + Int.random(in: 1..<30, using: &random)
                if kept.count > 2_050 { kept = kept.lowerBound + 50..<kept.upperBound }
                update()
            }
            draw(at: offset)
            if let there = blocks.settle(offset: offset, height: view, near: 4 * view) { offset = there }
            guard blocks.ids.contains(reading), blocks.top(of: blocks.ids.lowerBound) - offset < view else { break }
            if offset > 0 { #expect(abs(blocks.top(of: reading) - offset - at) < 0.001) }
            offset = max(offset - Double.random(in: 0..<view, using: &random), 0)
            let next = blocks.ids(from: offset, to: offset + 1).lowerBound
            #expect(next <= reading && reading - next <= 60)
            #expect(drawn.contains(next), "nothing drawn at the top")
            reading = next
        }
    }

    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}

struct LineWrapTests {
    @Test func aLineTakesTheRowsItsWordsDo() {
        #expect(LineWrap.rows("", columns: 40) == 1)
        #expect(LineWrap.rows("A short line", columns: 12) == 1)
        #expect(LineWrap.rows("A short line", columns: 11) == 2)
        #expect(LineWrap.rows("You hit the guard", columns: 8) == 3)
        // A space after a full row takes none of the next
        #expect(LineWrap.rows("four four", columns: 4) == 2)
    }

    @Test func aWordLongerThanARowGoesOnOverTheNext() {
        #expect(LineWrap.rows(String(repeating: "-", count: 80), columns: 40) == 2)
        #expect(LineWrap.rows(String(repeating: "-", count: 81), columns: 40) == 3)
        #expect(LineWrap.rows("a " + String(repeating: "-", count: 40), columns: 40) == 2)
    }

    @Test func theTimeBeforeALineCounts() {
        #expect(LineWrap.rows("A short line", columns: 24, stamp: 13) == 2)
        #expect(LineWrap.rows("A short line", columns: 25, stamp: 13) == 1)
    }

    @Test func anEastAsianCharacterIsTwoWide() {
        #expect(LineWrap.rows("你好世界", columns: 8) == 1)
        #expect(LineWrap.rows("你好世界", columns: 7) == 2)
        #expect(LineWrap.rows("åäö", columns: 3) == 1)
    }

    @Test func noColumnsAreOne() {
        #expect(LineWrap.rows("ab", columns: 0) == 2)
    }
}
