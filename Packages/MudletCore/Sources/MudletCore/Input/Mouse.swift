// A mouse or trackpad on the game's text: Android's protocol/Mouse.kt, without its map's wheel, and the offset its
// console's wheelScroll moves to.

/// A mouse wheel's turns on a console, as desktop Mudlet's console takes them (`TTextEdit::wheelEvent()`): three rows
/// a notch, one with Shift, half the rows on the screen with Control. A turn of less than a row is kept, in whole
/// degrees as desktop keeps it, for the next, so a smooth wheel scrolls as far as a notched one.
public struct ConsoleWheel: Sendable, Hashable {
    private static let notchDegrees = 15.0
    private static let rowsANotch = 3.0

    private var remainderDegrees = 0

    public init() {}

    /// The rows the console scrolls down, or up where negative, for a turn of notches, positive toward the player,
    /// with shift and control held, on a console screenRows rows high
    public mutating func rows(notches: Double, shift: Bool, control: Bool, screenRows: Int) -> Int {
        let perNotch = shift ? 1.0 : control ? Double(qRound(Double(screenRows) / 2)) : Self.rowsANotch
        let degrees = notches * Self.notchDegrees * perNotch + Double(remainderDegrees)
        let rows = qRound(degrees / Self.notchDegrees)
        // Desktop keeps it in a QPoint, which drops the fraction
        remainderDegrees = Int(degrees - Self.notchDegrees * Double(rows))
        return rows
    }

    /// Where a console scrolled to `offset` goes for a turn of `rows`, each `rowHeight` high, kept `within` its ends,
    /// as Android's console scrolls by its rows' pixels rather than the platform's distance
    public static func offset(_ offset: Double, rows: Int, rowHeight: Double, within ends: ClosedRange<Double>)
        -> Double
    {
        min(max(offset + Double(rows) * rowHeight, ends.lowerBound), ends.upperBound)
    }
}

/// What a right click on a line of a console does where it is let go
public enum RightClick: Sendable, Hashable {
    case lineMenu, linkMenu, reveal, nothing

    /// What a right click does on a line, onLink or not, of which link is what IEngine.link said of the link there, nil
    /// where it said nothing, as desktop's console does on the release (`TTextEdit::mouseReleaseEvent()`): on a spoiler
    /// not yet revealed it reveals it, even a disabled one; else on a link that is not disabled it opens its menu where
    /// it has one; elsewhere on a link nothing, and off one the console's own menu, the line's here. Android's
    /// rightClick().
    public init(onLink: Bool, link: ConsoleLink?) {
        if !onLink {
            self = .lineMenu
        } else if let link {
            if link.spoiler && !link.revealed {
                self = .reveal
            } else if link.disabled || !link.menu {
                self = .nothing
            } else {
                self = .linkMenu
            }
        } else {
            self = .nothing
        }
    }
}

// Qt's qRound: halves away from zero
private func qRound(_ value: Double) -> Int {
    Int(value >= 0 ? (value + 0.5).rounded(.down) : (value - 0.5).rounded(.up))
}
