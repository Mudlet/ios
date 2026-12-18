import Foundation

/// Where the game screen shows the app's map to be read and used: not at all, in front of the console, or beside it
public enum MapPlace: Sendable, Hashable { case none, inFront, beside }

/// What the game screen keeps of where the app's map is, which outlasts a rotation and a window resized: inFront, the
/// map button pressed where the map cannot be beside the text, and besideHidden, the map beside the text put away with
/// it. Where the screen is wide enough for both, as desktop Mudlet's mapper is docked at the main window's side, the
/// map is beside the text unless put away; a map in front that the screen widens under goes beside it, and a map
/// beside the text that the screen narrows under goes, leaving the text, as on a phone.
public struct MapPlacement: Sendable, Hashable {
    /// Where the map beside the text starts: Android's expanded window width, which an iPad in landscape and a 13" one
    /// either way reach, and a Split View half does not
    public static let besideLeastWidth = 840.0

    /// The narrowest the console is left beside the map, and the narrowest the map is given
    public static let consoleLeastWidth = 480.0
    public static let mapLeastWidth = 360.0

    // The share of the screen the map is given where that leaves both their least
    static let mapShare = 0.4

    public var inFront: Bool
    public var besideHidden: Bool

    public init(inFront: Bool = false, besideHidden: Bool = false) {
        self.inFront = inFront
        self.besideHidden = besideHidden
    }

    /// Where the map is on a game screen it fits beside the text on or not (fitsBeside)
    public func place(fits: Bool) -> MapPlace {
        if fits { return inFront || !besideHidden ? .beside : .none }
        return inFront ? .inFront : .none
    }

    /// What the map button, or desktop's Alt+M, makes of this on a game screen it fits beside the text on or not
    public func toggled(fits: Bool) -> MapPlacement {
        switch place(fits: fits) {
        case .beside: return MapPlacement(inFront: false, besideHidden: true)
        case .inFront: return MapPlacement(inFront: false, besideHidden: besideHidden)
        case .none: return fits ? MapPlacement() : MapPlacement(inFront: true, besideHidden: besideHidden)
        }
    }

    /// Whether the map may stand beside the text on a game screen width points wide, with the setting beside ("Map
    /// beside the text") and, with scriptMapper, a script's mapper window on the screen, which is the map then, as
    /// desktop's one mapper is
    public static func fitsBeside(width: Double, beside: Bool, scriptMapper: Bool) -> Bool {
        beside && !scriptMapper && width >= besideLeastWidth
    }

    /// How wide the map beside the text is on a game screen width points wide, which it fitsBeside on
    public static func besideWidth(_ width: Double) -> Double {
        min(max(width * mapShare, mapLeastWidth), width - consoleLeastWidth)
    }

    /// Whether a script's mapper window is among windows and on the screen
    public static func scriptMapperShown(_ windows: [ScriptWindowInfo]) -> Bool {
        windows.contains { $0.kind == "mapper" && $0.shown }
    }
}
