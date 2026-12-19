import MudletCore
import SwiftUI

extension EnvironmentValues {
    /// The profile's mapper window's map (an AppMapModel of target .mapper), which the game screen gives the script
    /// windows it shows, so a window of kind mapper draws it
    @Entry var scriptMapper: AppMapModel?
}

/// A script's mapper window as the script windows' host shows it, in the space it gives it: the profile's mapper map
/// (scriptMapper), told the window's size in its pixels, which its frames are drawn at, drawn by ScriptMapView, as a
/// page of the dock when page. Nothing while the game screen gives no map.
struct ScriptMapperWindow: View {
    let window: ScriptWindowInfo
    var page = false

    @Environment(\.scriptMapper) private var model

    var body: some View {
        if let model {
            GeometryReader { geometry in
                ScriptMapView(model: model, rect: CGRect(origin: .zero, size: geometry.size), page: page)
            }
            .onChange(of: window.geometry, initial: true) { _, geometry in
                model.windowSize = Size(width: geometry.width, height: geometry.height)
            }
        }
    }
}
