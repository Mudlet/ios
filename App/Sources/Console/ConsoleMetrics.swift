import MudletCore
import UIKit

/// The main console's grid of characters, which the game is told as its screen size (NAWS), as Android's Console.kt
/// measures it
enum ConsoleMetrics {
    // The keyboard and a pinch resize the console in many small steps: only where it comes to rest goes to the game
    static let settle = Duration.milliseconds(200)

    // A run of characters, shaped as a line of game text is, rather than one on its own
    private static let cellsMeasured = 100

    /// One character of the console's font, the monospaced system font at points: its advance and its line's height
    @MainActor
    static func cell(points: CGFloat) -> CGSize {
        let font = UIFont.monospacedSystemFont(ofSize: points, weight: .regular)
        let row = String(repeating: "M", count: cellsMeasured) as NSString
        let width = row.size(withAttributes: [.font: font]).width / CGFloat(cellsMeasured)
        return CGSize(width: width, height: font.lineHeight)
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
