import MudletCore
import UIKit

/// The main console's grid of characters, which the game is told as its screen size (NAWS), as Android's Console.kt
/// measures it
enum ConsoleMetrics {
    /// One character of font at points: its advance, the average one's in a font of many widths, and its line's height
    @MainActor
    static func cell(_ font: ConsoleFont = .device, points: CGFloat) -> CGSize {
        let drawn = font.uiFont(size: points)
        let row = font.widthSample as NSString
        let width = row.size(withAttributes: [.font: drawn]).width / CGFloat(row.length)
        return CGSize(width: width, height: drawn.lineHeight + max(drawn.leading, 0))
    }

    /// The columns and rows of cell that fit in console, sidePadding narrower; nil before the console is laid out
    static func fit(_ console: CGSize, sidePadding: CGFloat, cell: CGSize) -> StartSizes.Screen? {
        guard console.width > 0, console.height > 0, cell.width > 0, cell.height > 0 else { return nil }
        let columns = Int(((console.width - sidePadding) / cell.width).rounded(.down))
        let rows = Int((console.height / cell.height).rounded(.down))
        return StartSizes.Screen(columns: min(max(columns, 1), 65535), rows: min(max(rows, 1), 65535))
    }

    /// The text size a pinch reaches from points, its fingers magnification times as far apart as they came down; the
    /// setting keeps it within its range
    static func pinched(from points: Int, magnification: CGFloat) -> Int {
        Int((CGFloat(points) * magnification).rounded())
    }
}
