import MudletCore
import SwiftUI

extension EnvironmentValues {
    /// The profile's mapper window's map (an AppMapModel of target .mapper), which the game screen gives the script
    /// windows it shows, so a window of kind mapper draws it
    @Entry var scriptMapper: AppMapModel?
    /// Whether something the game screen shows over or beside the script windows has Escape for its own key command
    /// (the search bar's close, the app's map in front sending it back), which a map's panel and its exit's Cancel
    /// (ExitLinkBanner) then leave to it. For the app's own map, the search bar alone.
    @Entry var escapeTaken = false
    /// Whether the app's map is in front of the script windows, which are then only hidden, so a mapper's page of the
    /// dock still under them would share the map's key commands (zoom, search, centre) with it
    @Entry var appMapInFront = false
    /// The room search's key on a mapper's page of the dock: the text there keeps Command-F for its own search, so this
    /// is the key of the app's map beside the text, which never shows as well as a mapper, or none while it is bound
    @Entry var besideSearchKey: KeyboardShortcut?
}

/// Whether a map shows what Escape closes: a corner's panel, or the Cancel of an exit waiting for its room. For the
/// input line to leave it the key, as a focused field has a key before any key command does.
struct MapTakesEscape: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// A script's mapper window as the script windows' host shows it: the profile's mapper map (scriptMapper), told the
/// window's size in its pixels, which its frames are drawn at, drawn by ScriptMapView. Given a corner, it is drawn
/// there in the game area's points, with its panel beside it on request; otherwise in the space the host gives it,
/// filling a page of the dock under the map's own controls when page, else under its panel. Nothing while the game
/// screen gives no map.
struct ScriptMapperWindow: View {
    let window: ScriptWindowInfo
    var corner: MapCorner?
    var page = false

    @Environment(\.scriptMapper) private var model

    var body: some View {
        if let model {
            Group {
                if let corner {
                    ScriptMapView(model: model, rect: .zero, corner: corner)
                } else {
                    GeometryReader { geometry in
                        ScriptMapView(model: model, rect: CGRect(origin: .zero, size: geometry.size), page: page)
                    }
                }
            }
            .onChange(of: window.geometry, initial: true) { _, geometry in
                model.windowSize = Size(width: geometry.width, height: geometry.height)
            }
        }
    }
}
