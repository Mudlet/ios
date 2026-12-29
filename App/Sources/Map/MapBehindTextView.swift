import MudletCore
import SwiftUI

/// The app's map behind the main console's text, filling the console and following the player: laid out as the engine
/// will draw the map for this size (MapFit's asRedrawn), as strong as keeps text in foreground on background readable
/// over its frame's colours (MapBehindText), easing up to a stronger frame's and at once down to a fainter one's, and
/// none where even the console's own background leaves the text too faint. It takes no touches, which go to the text,
/// and VoiceOver skips it, as the map in front is there to be read. Colours are 0xRRGGBB.
struct MapBehindTextView: View {
    let model: AppMapModel
    let foreground: Int
    let background: Int

    @State private var shown: Float = 0

    var body: some View {
        let target = alpha
        GeometryReader { geometry in
            if let frame = model.frame, let image = model.image, target > 0 {
                let fit = MapFit(
                    frameW: frame.size.width, frameH: frame.size.height,
                    box: PxRect(0, 0, geometry.size.width, geometry.size.height), asRedrawn: true)
                Image(uiImage: image)
                    .resizable()
                    .frame(width: fit.drawn.w, height: fit.drawn.h)
                    .position(x: fit.drawn.x + fit.drawn.w / 2, y: fit.drawn.y + fit.drawn.h / 2)
                    // The lower of the two until the easing has caught up, so the text is never too faint over a new frame
                    .opacity(Double(min(shown, target)))
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: target, initial: true) { _, new in
            if new < shown {
                shown = new
            } else {
                withAnimation(.easeInOut(duration: 0.3)) { shown = new }
            }
        }
    }

    // Over a map of any colour before a frame has come, and so that colours which leave the map no room draw none
    private var alpha: Float {
        let anyMap = MapBehindText.alpha(foreground: foreground, background: background)
        guard anyMap > 0 else { return 0 }
        guard let tones = model.tones else { return anyMap }
        return MapBehindText.alpha(foreground: foreground, background: background, tones: tones)
    }
}

/// How strongly the console's text shows behind the map in front, whose frame is drawn cut out (AppMapModel.cutOut):
/// as keeps the map's rooms and exits at 3:1 against text in foreground on background (TextBehindMap), over the map's
/// own background colour, under, which the console is drawn on. None before a cut-out frame has come.
struct TextBehindMapStyle {
    let alpha: Float
    let under: Color

    @MainActor
    init(model: AppMapModel, foreground: Int, background: Int) {
        alpha = TextBehindMap.alpha(ground: model.ground, foreground: foreground, background: background)
        let rgb = model.ground?.background ?? background
        under = Color(
            red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
}

/// The app's map small in the console's corner, where corner puts it in console, both in points (MapCorner.ofAppMap at a
/// scale of 1, the console mirrored in a right-to-left language as the windows are): the frame drawn for the map behind
/// the text, cut down to it, as large as it is drawn there, the player, whom it follows, in its middle (MapFit's
/// centred); and its panel beside it on request, from a button over the map's top corner: the zoom buttons, the button
/// that centres it on the player, the area and level, and a button that hides it (onHide). A tap on the map brings the
/// map to the front (onOpen). VoiceOver reads the map as one button, where the player is, then the button that shows the
/// controls, then the controls.
struct MapCornerView: View {
    let model: AppMapModel
    let corner: MapCorner
    let console: PxRect
    let onOpen: () -> Void
    let onHide: () -> Void

    @Environment(\.escapeTaken) private var escapeTaken
    @State private var controls = false
    /// What the panel shows, all of it
    @State private var panelHeight = CGFloat.infinity

    var body: some View {
        let map = corner.map
        ZStack(alignment: .topLeading) {
            mapButton
                .frame(width: map.w, height: map.h)
                .offset(x: map.x, y: map.y)
            // Over the map's top corner on the side it is drawn against
            controlsButton
                .offset(x: corner.right ? map.right - 44 : map.x, y: map.y)
            if controls {
                panel
                    .frame(
                        width: corner.panel.w, height: corner.panel.h, alignment: corner.below ? .top : .bottom
                    )
                    .offset(x: corner.panel.x, y: corner.panel.y)
            }
        }
        .accessibilityElement(children: .contain)
        .modifier(MapAnnouncements(model: model))
        .onChange(of: controls) { _, shown in
            // VoiceOver moves on to what the panel shows, as a sighted player's eye does
            if shown { AccessibilityNotification.LayoutChanged().post() }
        }
    }

    private var mapButton: some View {
        Button(action: onOpen) {
            GeometryReader { geometry in
                if let frame = model.frame, let image = model.image {
                    let fit = MapFit.centred(
                        frameW: frame.size.width, frameH: frame.size.height, whole: console,
                        box: PxRect(0, 0, geometry.size.width, geometry.size.height))
                    let shift = model.mover.shift
                    let width = fit.drawn.w * shift.scale
                    let height = fit.drawn.h * shift.scale
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: width, height: height)
                        .position(
                            x: fit.drawn.x + shift.x * fit.scale + width / 2,
                            y: fit.drawn.y + shift.y * fit.scale + height / 2)
                }
            }
            // The engine's frame and the shift of its moves run left to right in every language, as in MapCanvas
            .environment(\.layoutDirection, .leftToRight)
            .clipped()
            .background(Color.black)
            .overlay { Rectangle().strokeBorder(Color.secondary, lineWidth: 1) }
            // Clipping leaves touches to the whole frame, which is drawn as large as the console: over the text beside
            // this, and Reconnect above it
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityHint(Text(.appMapCornerOpen))
    }

    private var label: LocalizedStringResource {
        guard let view = model.mover.view else { return .appMapCorner }
        guard let room = view.rooms.first(where: { $0.id == view.playerRoom })?.name, !room.isEmpty else {
            return .appMapCornerArea(view.areaName)
        }
        return .appMapCornerRoom(view.areaName, room)
    }

    private var controlsButton: some View {
        Button {
            controls.toggle()
        } label: {
            Label {
                Text(controls ? LocalizedStringResource.mapControlsHide : .mapControlsShow)
            } icon: {
                Image(systemName: controls ? "chevron.up.circle.fill" : "slider.horizontal.3")
            }
            .labelStyle(.iconOnly)
            // As large as the circle takes
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: 32, height: 32)
            .background(.regularMaterial, in: Circle())
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .contentShape(.hoverEffect, Circle())
        }
        .buttonStyle(.plain)
    }

    // As small as what it shows, scrolling where the corner's room for it is less: one scroll view for both, as another
    // layout in its place as a button comes or goes would lose VoiceOver's place and the keyboard's
    private var panel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                // The panel's width is the corner's, which four buttons outgrow at the accessibility sizes
                ViewThatFits(in: .horizontal) {
                    HStack { panelButtons }
                    VStack(alignment: .leading) { panelButtons }
                }
                if let view = model.mover.view {
                    MapPlaceBar(model: model, view: view)
                }
            }
            .padding(4)
            .modifier(PhoneBarTextSize())
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                panelHeight = $0
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: panelHeight)
        // Thicker than the bars': over the game's text, the accent on those falls short of 4.5 to 1 in the dark appearance
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityAction(.escape) { controls = false }
        .preference(key: MapTakesEscape.self, value: true)
        .background {
            // Escape closes it, as it does a popover: a button no one sees, for its key command alone
            Button {
                controls = false
            } label: {
                Text(.mapControlsHide)
            }
            .keyboardShortcut(.cancelAction)
            // The search bar and the selected lines have Escape first
            .disabled(escapeTaken)
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var panelButtons: some View {
        if let frame = model.frame {
            let centre = MapPoint(Double(frame.size.width) / 2, Double(frame.size.height) / 2)
            iconButton(.mapZoomOut, "minus.magnifyingglass") { model.zoom(in: false, centre: centre) }
            iconButton(.mapZoomIn, "plus.magnifyingglass") { model.zoom(in: true, centre: centre) }
        }
        if model.mover.view != nil, !model.mover.following {
            iconButton(.mapFollow, "location.fill") {
                model.run { () throws(EngineRefusal) in try model.mover.followPlayer() }
            }
        }
        iconButton(.appMapCornerHide, "eye.slash", perform: onHide)
    }

    private func iconButton(_ label: LocalizedStringResource, _ symbol: String, perform: @escaping () -> Void)
        -> some View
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
