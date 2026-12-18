/// Where the jump to the newest line goes in the console, clear of the movement pad over the text wherever the player
/// put the pad.
public enum JumpSpot {
    /// Where the jump to the newest line of jump's size goes in a console of area, margin in from its edges: its
    /// bottom end corner (ltr for the right), or right above clearOf where that would put it under it, else its
    /// bottom start corner. Where neither is clear and there is no room above, no place of its size is clear of a
    /// rectangle across both bottom corners: it is then as high as it goes above clearOf, as little under it as it can
    /// be. Left to right, as clearOf is. The jump's place, of its size.
    public static func jumpSpot(area: Size, jump: Size, margin: Int, ltr: Bool, clearOf: PxRect?) -> Rect {
        let right = area.width - margin - jump.width
        let (end, start) = ltr ? (right, margin) : (margin, right)
        let bottom = area.height - margin - jump.height
        let above = clearOf.map { roundToInt($0.y - Double(margin) - Double(jump.height)) }
        func clear(_ x: Int, _ y: Int) -> Bool {
            guard let clearOf else { return true }
            let m = Double(margin)
            let inflated = PxRect(Double(x) - m, Double(y) - m, Double(jump.width) + 2 * m, Double(jump.height) + 2 * m)
            return !overlaps(inflated, clearOf)
        }
        let spot: (x: Int, y: Int)
        if clear(end, bottom) {
            spot = (end, bottom)
        } else if let above, above >= margin {
            spot = (end, above)
        } else if clear(start, bottom) {
            spot = (start, bottom)
        } else {
            spot = (end, max(above ?? bottom, 0))
        }
        return Rect(x: spot.x, y: spot.y, width: jump.width, height: jump.height)
    }

    // Compose's Rect.overlaps: rectangles that only touch do not
    private static func overlaps(_ a: PxRect, _ b: PxRect) -> Bool {
        !(a.right <= b.x || b.right <= a.x) && !(a.bottom <= b.y || b.bottom <= a.y)
    }

    // Kotlin's roundToInt(), Java's Math.round: a half rounds up, toward positive infinity, -2.5 to -2
    private static func roundToInt(_ value: Double) -> Int { Int((value + 0.5).rounded(.down)) }
}
