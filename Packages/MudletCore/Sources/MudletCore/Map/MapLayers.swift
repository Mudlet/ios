import Foundation

/// What of the app's map the game screen draws round the main console, from the settings "See-through map and text"
/// (behindText), "Map in the corner" (inCorner) and "Map beside the text" (besideText), whether a script's mapper is
/// shown (scriptMapper) and drawn (scriptMapperDrawn), the screen's width in points and where the player put the map
/// (placement). One map is read at a time: in front of the console or beside it, or else behind its text or in its
/// corner, never both of those.
public struct MapLayers: Sendable, Hashable {
    /// Where the map is to be read and used
    public var place: MapPlace
    /// Whether the map may stand beside the text, which decides what the map button does (MapPlacement.toggled)
    public var fits: Bool
    /// How wide the map beside the text is, 0 while it is not there
    public var besideWidth: Double
    /// The map faint behind the console's text
    public var mapBehind: Bool
    /// The console's text faint behind the map in front
    public var textBehind: Bool
    /// Whether each frame is cut out (AppMapModel.textBehind): while the text is behind the map in front, and while
    /// the map is behind the text, so the swap has a cut-out frame from the first; not beside, where it covers nothing
    public var cutOut: Bool
    /// The map small in the console's corner, where MapCorner.ofAppMap finds it room and a frame with rooms has come
    public var corner: Bool
    /// Whether the engine is asked for the map at the console's size: while no map in front or beside asks at its own
    public var asksAtConsole: Bool

    public init(
        width: Double, behindText: Bool, inCorner: Bool, besideText: Bool, scriptMapper: Bool, scriptMapperDrawn: Bool,
        placement: MapPlacement
    ) {
        fits = MapPlacement.fitsBeside(width: width, beside: besideText, scriptMapper: scriptMapper)
        place = placement.place(fits: fits)
        besideWidth = place == .beside ? MapPlacement.besideWidth(width) : 0
        // As Android's GameScreen: a mapper shown keeps the map from beside the text, so the area is wide enough to
        // dock it, while only one drawn, not one waiting as a page, is the map read in its place
        mapBehind = behindText && !scriptMapperDrawn && place == .none
        textBehind = behindText && place == .inFront
        cutOut = behindText && place != .beside
        corner = inCorner && !behindText && !scriptMapperDrawn && place == .none
        asksAtConsole = place == .none
    }
}
