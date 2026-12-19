import Foundation

/// A mouse wheel's or trackpad's turns on a map, as desktop Mudlet's map takes them (TMapPainter::zoomAtPoint()): a
/// notch away from the player zooms in by 7%, toward them out, and five notches' worth with Control
public enum MapWheel {
    static let notchZoom = 1.07
    static let controlNotches = 5.0

    /// The points an iPad's pan recognizer moves for a mouse wheel's notch (its discrete scroll), which iOS documents
    /// nowhere: a guess, as Android's is its scroll delta of one a notch, to be measured on a device with a mouse
    public static let pointsANotch = 10.0

    /// A mouse wheel's discrete scroll by scrolledY points, as a pan recognizer's translation gives it, in notches,
    /// positive toward the player while the content moves up with them. The translation follows iPadOS's Natural
    /// Scrolling, on by default, which reverses it, as Qt's wheel does on macOS: UIKit tells no turn of the wheel apart
    /// from the setting
    public static func notches(scrolledY: Double) -> Double {
        -scrolledY / pointsANotch
    }

    /// What a turn of notches, positive toward the player, scales the map by, with control held
    public static func zoom(notches: Double, control: Bool) -> Double {
        pow(notchZoom, -notches * (control ? controlNotches : 1))
    }

    /// The same turn as PointerEvent's wheelY: eighths of a degree, positive away from the player, five times over with
    /// control held, as the engine reads no keys from it
    public static func wheelY(notches: Double, control: Bool) -> Int {
        // Halves up, as Android rounds them
        Int((-notches * Double(ZoomNotches.wheelNotch) * (control ? controlNotches : 1) + 0.5).rounded(.down))
    }
}
