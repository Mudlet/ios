import Foundation

/// A mouse wheel's or trackpad's turns on a map, as desktop Mudlet's map takes them (TMapPainter::zoomAtPoint()): a
/// notch away from the player zooms in by 7%, toward them out, and five notches' worth with Control
public enum MapWheel {
    static let notchZoom = 1.07
    static let controlNotches = 5.0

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
