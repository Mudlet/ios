import Testing
@testable import MudletCore

/// The thumb of a console's scroll bar
struct ScrollThumbTests {
    private static let delta: Float = 0.01

    // 60 rows of 20 px in a console 300 px tall: 1200 px of rows, a quarter of them in view
    private func thumb(_ firstRow: Int, hidden: Int = 0, atEnd: Bool = false, rows: Int = 60, minSize: Float = 48) -> ScrollThumb? {
        ScrollThumb.of(rows: rows, firstRow: firstRow, firstRowHidden: hidden, rowHeight: 20, viewport: 300, atEnd: atEnd, minSize: minSize)
    }

    private func near(_ actual: Float?, _ expected: Float) -> Bool {
        guard let actual else { return false }
        return abs(actual - expected) <= Self.delta
    }

    @Test func theThumbIsAsMuchOfTheTrackAsTheRowsInViewAreOfAllRows() {
        #expect(near(thumb(0)?.size, 75))
        #expect(near(thumb(0, rows: 20)?.size, 225))
    }

    @Test func theThumbIsWhereTheRowsInViewAreAmongAllRows() {
        #expect(near(thumb(0)?.offset, 0))
        // Half way: 450 of the 900 px there are to scroll, so half of the 225 px the thumb can travel
        #expect(near(thumb(22, hidden: 10)?.offset, 112.5))
        #expect(near(thumb(45)?.offset, 225))
    }

    @Test func atTheEndTheThumbIsAtTheBottomWhateverTheRowsHeights() {
        // Taller rows than the average came into view, so the first row's number alone would leave it short
        #expect(near(thumb(40, atEnd: true)?.offset, 225))
        // And rows past the end the list knows of put it no lower
        #expect(near(thumb(50)?.offset, 225))
    }

    @Test func aDragMovesTheRowsAsFarAsTheThumbMovesAlongItsTrack() {
        // 900 px of rows for the thumb's 225 px
        #expect(near(thumb(0)?.rowsPerPixel, 4))
    }

    @Test func theThumbIsNeverTooShortToTake() {
        let long = thumb(0, rows: 6000)
        #expect(near(long?.size, 48))
        // The thumb still reaches both ends: 119700 px of rows for its 252 px
        #expect(near(long?.rowsPerPixel, 475))
        #expect(near(thumb(5985, rows: 6000)?.offset, 252))
    }

    @Test func thereIsNoThumbInAConsoleTooShortForItToMove() {
        // A thumb as long as the track or longer would tell nothing, and no drag could move it
        #expect(thumb(0, minSize: 400) == nil)
        #expect(thumb(0, minSize: 300) == nil)
        #expect(thumb(0, minSize: 299.5) == nil)
        // A pixel to move along is enough: all 900 px of rows for it
        let short = thumb(45, minSize: 299)
        #expect(near(short?.size, 299))
        #expect(near(short?.offset, 1))
        #expect(near(short?.rowsPerPixel, 900))
    }

    @Test func thereIsNoThumbWhenEveryRowIsInView() {
        #expect(thumb(0, rows: 15) == nil)
        #expect(thumb(0, rows: 10) == nil)
        #expect(thumb(0, rows: 0) == nil)
        #expect(ScrollThumb.of(rows: 60, firstRow: 0, firstRowHidden: 0, rowHeight: 20, viewport: 0, atEnd: false, minSize: 48) == nil)
    }

    @Test func theThumbIsWhiteOnADarkConsoleAndBlackOnALightOne() {
        // By the console's relative luminance: white and black contrast equally with one of 0.1791
        #expect(ScrollThumb.whiteOn(0))
        #expect(ScrollThumb.whiteOn(0.179))
        #expect(!ScrollThumb.whiteOn(0.18))
        #expect(!ScrollThumb.whiteOn(1))
    }
}
