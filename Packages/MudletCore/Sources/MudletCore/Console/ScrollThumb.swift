/// The thumb of a console's scroll bar, along a track as long as the rows' view is tall: its offset from the track's top
/// and its size, in pixels, and rowsPerPixel, how far the rows move, in pixels, for each pixel the thumb is dragged.
///
/// Float, as Android's, so that a thumb lands on the same pixel.
public struct ScrollThumb: Sendable, Hashable {
    public var offset: Float
    public var size: Float
    public var rowsPerPixel: Float

    public init(offset: Float, size: Float, rowsPerPixel: Float) {
        self.offset = offset
        self.size = size
        self.rowsPerPixel = rowsPerPixel
    }

    /// The thumb of a list of rows rows, each about rowHeight pixels tall, in a viewport pixels tall: the row firstRow
    /// is the first in view, firstRowHidden pixels of it above the top. atEnd is that the list can go no further, which
    /// rows of unequal height would otherwise leave the thumb short of. The thumb is never shorter than minSize, so that
    /// a finger can take it. Nil when it would have less than a pixel to move along the track: every row is in view and
    /// there is nothing to scroll, or the track is too short for a thumb of minSize, which would tell nothing and could
    /// not be dragged.
    public static func of(rows: Int, firstRow: Int, firstRowHidden: Int, rowHeight: Float, viewport: Int, atEnd: Bool, minSize: Float) -> ScrollThumb? {
        if viewport <= 0 { return nil }
        let content = Float(rows) * rowHeight
        // Rows that all fit make it at least as long as the track
        let size = max(Float(viewport) * (Float(viewport) / content), minSize)
        let travel = Float(viewport) - size
        if travel < 1 { return nil }
        let range = content - Float(viewport)
        let scrolled = atEnd ? 1 : min(max((Float(firstRow) * rowHeight + Float(firstRowHidden)) / range, 0), 1)
        return ScrollThumb(offset: scrolled * travel, size: size, rowsPerPixel: range / travel)
    }

    /// Whether the thumb on a console whose colour has the relative luminance is the white one, else the black: the one
    /// that contrasts more with it, white when they tie, as the desktop's `TConsole::updateScrollBarStyle()` picks. The
    /// two contrast equally at 0.1791, where 1.05 / (l + 0.05) is (l + 0.05) / 0.05.
    public static func whiteOn(_ luminance: Float) -> Bool { luminance <= 0.1791 }
}
