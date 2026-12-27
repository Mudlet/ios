import MudletCore
import SwiftUI

/// The mapper window a script made (a Geyser.Mapper, or openMapWidget()'s dock), at rect in the game area's points, its
/// map model's target .mapper: the engine's last map frame of the window's size, drawn and touched as the app's map is
/// (MapCanvas), which the engine is asked to draw at the scale it is shown at. Where corner gives room beside a window
/// small for the game area, the map is drawn larger there, with why the engine refused a request, the exit waiting for
/// its room and the room picked over its bottom, as the app's map shows them, and its panel shows on request; as a page
/// of the dock, the map fills the page under the app's map's search and buttons (MapScreen); otherwise its panel is a
/// strip at the window's top and the map fills the rest. VoiceOver reads the map before its panel, as one group.
struct ScriptMapView: View {
    let model: AppMapModel
    let rect: CGRect
    var corner: MapCorner?
    var page = false

    @State private var controls = false
    @Environment(\.escapeTaken) private var escapeTaken
    @Environment(\.appMapInFront) private var appMapInFront

    var body: some View {
        Group {
            if let corner {
                cornered(corner)
            } else if page {
                MapScreen(model: model, transfers: false)
                    // Two owners of a key command leave which one runs to chance
                    .disabled(appMapInFront)
                    .frame(width: rect.width, height: rect.height)
                    .background(Color.black)
                    .offset(x: rect.minX, y: rect.minY)
            } else {
                VStack(spacing: 0) {
                    MapPanel(model: model, maxInfoHeight: rect.height * 0.4)
                        .frame(maxHeight: rect.height * 0.6)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // As MapSearchBar: its light colours are lost on the map's black
                        .background(probeAsOnMain ? Color.clear : Color(.systemBackground), ignoresSafeAreaEdges: [])
                    MapCanvas(model: model)
                        .modifier(AskForMap(model: model))
                        .accessibilitySortPriority(1)
                }
                .frame(width: rect.width, height: rect.height)
                .background(Color.black)
                .offset(x: rect.minX, y: rect.minY)
            }
        }
        .accessibilityElement(children: .contain)
        // An exit waiting for its room is the edited map's: a tap on the map viewed only shows a room
        .onChange(of: model.frame?.viewOnly) { _, viewOnly in
            if viewOnly != false { model.rooms.pickExitRoom(nil) }
        }
    }

    private func cornered(_ corner: MapCorner) -> some View {
        let map = corner.map
        return ZStack(alignment: .topLeading) {
            // A touch anywhere else in the game area hides the controls as it comes down, and that touch goes no
            // further, as one outside a menu does and as on Android: a drag, too, so that the next one scrolls the text
            if controls {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in controls = false })
                    .accessibilityHidden(true)
            }
            MapCanvas(model: model)
                .modifier(AskForMap(model: model))
                .frame(width: map.w, height: map.h)
                .background(Color.black)
                // Over the map rather than in the panel, which is closed until asked for: a room tapped, a request
                // refused and the exit link's Cancel are seen without it
                .overlay(alignment: .bottom) {
                    MapNotices(model: model, maxHeight: map.h)
                }
                .offset(x: map.x, y: map.y)
                .accessibilitySortPriority(3)
            // Over the map's top corner on the side it is drawn against
            Button {
                controls.toggle()
            } label: {
                Label {
                    Text(controls ? LocalizedStringResource.mapControlsHide : .mapControlsShow)
                } icon: {
                    Image(systemName: controls ? "xmark.circle.fill" : "slider.horizontal.3")
                }
                .labelStyle(.iconOnly)
                .frame(width: 32, height: 32)
                .background(.regularMaterial, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .contentShape(.hoverEffect, Circle())
            }
            .buttonStyle(.plain)
            .help(Text(controls ? LocalizedStringResource.mapControlsHide : .mapControlsShow))
            .offset(x: corner.right ? map.right - 44 : map.x, y: map.y)
            .accessibilitySortPriority(2)
            if controls {
                cornerPanel(corner)
                    .accessibilitySortPriority(1)
            }
        }
        .onChange(of: controls) { _, shown in
            // VoiceOver moves on to what the panel shows, as a sighted player's eye does
            if shown { AccessibilityNotification.LayoutChanged().post() }
        }
        // What takes Escape covers the panel or is the player's next step, as a touch elsewhere is
        .onChange(of: escapeTaken) { _, taken in
            if taken { controls = false }
        }
    }

    // The panel against the map and the side of the area the map is drawn on, as small as what it shows, scrolling
    // where the corner's room for it is less
    private func cornerPanel(_ corner: MapCorner) -> some View {
        let panel = corner.panel
        let content = MapPanel(model: model, maxInfoHeight: corner.map.h * 0.4, notices: false)
        return ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { controls = false }
        .preference(key: MapTakesEscape.self, value: true)
        .background {
            // Escape closes it, as Back does on Android: a button no one sees, for its key command alone
            Button {
                controls = false
            } label: {
                Text(.mapControlsHide)
            }
            .keyboardShortcut(.cancelAction)
            // An exit waiting for its room has Escape for its own Cancel (ExitLinkBanner), and the search bar and the
            // app's map in front theirs (escapeTaken): two owners of a key command leave which one runs to chance
            .disabled(model.rooms.linking != nil || escapeTaken)
            .opacity(0)
            .accessibilityHidden(true)
        }
        .frame(
            width: panel.w, height: panel.h,
            alignment: Alignment(
                horizontal: corner.right ? .trailing : .leading, vertical: corner.below ? .top : .bottom)
        )
        .offset(x: panel.x, y: panel.y)
    }
}

/// What a map in a corner shows over its bottom, as the app's map does (MapScreen): why the engine refused a request,
/// the exit waiting for its room and the room picked, the card at most half of maxHeight high, and all of it at most
/// maxHeight, the map's, scrolling where it is more, so that its dismiss and Cancel stay on the map at the largest text
private struct MapNotices: View {
    let model: AppMapModel
    let maxHeight: CGFloat

    var body: some View {
        ViewThatFits(in: .vertical) {
            notices
            ScrollView { notices }
        }
        .frame(maxHeight: maxHeight, alignment: .bottom)
    }

    private var notices: some View {
        VStack(spacing: 4) {
            if let refusal = model.refusal {
                MapRefusal(refusal: refusal, model: model)
            }
            if let exit = model.rooms.linking, model.frame?.viewOnly == false {
                ExitLinkBanner(exit: exit, model: model)
            }
            if let room = model.rooms.room {
                RoomCard(room: room, model: model)
                    .frame(maxHeight: maxHeight / 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(4)
    }
}

/// Asks the engine for the map at the size it is shown at, as that changes
struct AskForMap: ViewModifier {
    let model: AppMapModel
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear { model.ask(size: geometry.size, scale: displayScale) }
                    .onChange(of: geometry.size) { _, size in model.ask(size: size, scale: displayScale) }
                    .onChange(of: displayScale) { _, scale in model.ask(size: geometry.size, scale: scale) }
                    .onChange(of: model.windowSize) { _, _ in model.ask(size: geometry.size, scale: displayScale) }
            }
        }
    }
}

/// What works a map that is not the app's map in front, beside it so none of it covers the map: the zoom buttons, the
/// switch to editing it, the button that centres it on the player while it does not follow them, the area and level
/// shown, and the frame's map info at most maxInfoHeight high; with notices, then why the engine refused a request,
/// the exit waiting for its room and the room picked, which a map in a corner shows over itself instead (MapNotices)
struct MapPanel: View {
    let model: AppMapModel
    let maxInfoHeight: CGFloat
    var notices = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // The button that centres the map goes under the others in a panel narrower than four buttons, as a
            // corner's is, and each under the one before where three do not fit, at the largest text sizes
            ViewThatFits(in: .horizontal) {
                HStack {
                    mapButtons
                    followButton
                }
                VStack(alignment: .leading) {
                    HStack { mapButtons }
                    followButton
                }
                VStack(alignment: .leading) {
                    mapButtons
                    followButton
                }
            }
            if let view = model.mover.view, model.frame != nil {
                MapPlaceBar(model: model, view: view)
            }
            if let info = model.frame?.info, !info.lines.isEmpty {
                ScrollView {
                    MapInfoBox(info: info)
                        // Its colours are for the map, which shows through its box, not for the panel
                        .background(probeInfoAsFirst ? Color.clear : MapInfoBox.groundIsBlack(for: info) ? Color.black : .white)
                }
                .frame(maxHeight: maxInfoHeight)
                .fixedSize(horizontal: false, vertical: true)
            }
            if notices {
                if let refusal = model.refusal {
                    Text(.mapRefused(refusal))
                        .font(.footnote)
                }
                if let exit = model.rooms.linking, model.frame?.viewOnly == false {
                    ExitLinkBanner(exit: exit, model: model)
                }
                if let room = model.rooms.room {
                    RoomCard(room: room, model: model)
                }
            }
        }
        .padding(4)
    }

    @ViewBuilder private var mapButtons: some View {
        if let frame = model.frame {
            let centre = MapPoint(Double(frame.size.width) / 2, Double(frame.size.height) / 2)
            button(.mapZoomOut, "minus.magnifyingglass") { model.zoom(in: false, centre: centre) }
            button(.mapZoomIn, "plus.magnifyingglass") { model.zoom(in: true, centre: centre) }
            Toggle(isOn: editing) {
                Label {
                    Text(.mapEdit)
                } icon: {
                    Image(systemName: "pencil")
                }
            }
            .toggleStyle(.iconTarget)
        }
    }

    @ViewBuilder private var followButton: some View {
        if model.mover.view != nil, !model.mover.following {
            button(.mapFollow, "location.fill") {
                model.run { () throws(EngineRefusal) in try model.mover.followPlayer() }
            }
        }
    }

    // On while the map is edited: it follows the engine's next frame, not the tap
    private var editing: Binding<Bool> {
        Binding {
            model.frame?.viewOnly == false
        } set: { edit in
            model.run { () throws(EngineRefusal) in try model.engine.setMapViewOnly(!edit) }
        }
    }

    private func button(_ label: LocalizedStringResource, _ symbol: String, perform: @escaping () -> Void) -> some View
    {
        Button(action: perform) {
            Label {
                Text(label)
            } icon: {
                Image(systemName: symbol)
            }
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44)
        }
    }
}

nonisolated(unsafe) var probeInfoAsFirst = false
