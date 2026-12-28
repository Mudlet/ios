import MudletCore
import SwiftUI
import UIKit

/// The app's map where the game screen shows it round the main console (MapLayers): beside the console on the trailing
/// side on a wide screen, in front of it in its place, or else faint behind its text or small in its corner, never both.
/// The map in front swaps with the console, which stays laid out under it, drawn faintly over the map's background
/// colour (TextBehindMapStyle) with the setting behindText, and hidden from touches, VoiceOver and the eye otherwise.
/// Escape, VoiceOver's escape and the title bar's MapToggleButton send it back. While neither the map in front nor
/// the map beside asks for the map at its own size, this asks for it at the console's, drawn or not, so the corner has
/// its frame and the swap has the last one to show at once. It spans the game screen's width, which decides whether the
/// map fits beside the text; it says so to MapToggleButton through MapFitsBeside.
///
/// The console draws its text over a clear background: this paints the console's background (0xRRGGBB, as foreground)
/// under it, so the map behind the text is between the two. windows are the rects drawn over the console, in its
/// points, that the map in the corner keeps clear of, in the coordinates the game screen places them in, so a
/// right-to-left layout mirrors both alike. hideCorner turns the setting inCorner off, from the corner's button.
struct GameMapLayers<Console: View>: View {
    let model: AppMapModel
    let foreground: Int
    let background: Int
    let behindText: Bool
    let inCorner: Bool
    let besideText: Bool
    let scriptMapper: Bool
    let scriptMapperDrawn: Bool
    @Binding var placement: MapPlacement
    /// The window's own id, as the map is the game's, which another window may show too (`WindowMap.id`)
    let window: UUID
    let windows: [CGRect]
    /// Each gives the map in front a hardware keyboard's focus
    let focusRequests: Int
    /// The game's own input line has the keyboard
    let typing: Bool
    /// The room search's key in the map beside the text: two owners of a key command leave which one runs to chance
    let besideSearchKey: KeyboardShortcut?
    let hideCorner: () -> Void
    /// Gives a hardware keyboard to the game's input line, as Escape does in the map beside the text
    let toInputLine: () -> Void
    let console: Console

    @Environment(\.displayScale) private var displayScale
    @Environment(\.escapeTaken) private var escapeTaken
    @State private var beside = CoverProbe()
    @State private var textShown: Float = 0
    /// The map was last beside the text, or came in front from there, as the window grew too narrow for both
    @State private var cameFromBeside = false

    init(
        model: AppMapModel, foreground: Int, background: Int, behindText: Bool, inCorner: Bool, besideText: Bool,
        scriptMapper: Bool, scriptMapperDrawn: Bool, placement: Binding<MapPlacement>, window: UUID,
        windows: [CGRect] = [],
        focusRequests: Int = 0, typing: Bool = false, besideSearchKey: KeyboardShortcut? = nil,
        hideCorner: @escaping () -> Void, toInputLine: @escaping () -> Void = {},
        @ViewBuilder console: () -> Console
    ) {
        self.model = model
        self.foreground = foreground
        self.background = background
        self.behindText = behindText
        self.inCorner = inCorner
        self.besideText = besideText
        self.scriptMapper = scriptMapper
        self.scriptMapperDrawn = scriptMapperDrawn
        _placement = placement
        self.window = window
        self.windows = windows
        self.focusRequests = focusRequests
        self.typing = typing
        self.besideSearchKey = besideSearchKey
        self.hideCorner = hideCorner
        self.toInputLine = toInputLine
        self.console = console()
    }

    var body: some View {
        GeometryReader { geometry in
            let layers = MapLayers(
                width: Double(geometry.size.width), behindText: behindText, inCorner: inCorner,
                besideText: besideText, scriptMapper: scriptMapper, scriptMapperDrawn: scriptMapperDrawn,
                placement: placement)
            HStack(spacing: 0) {
                consoleArea(layers)
                if layers.place == .beside {
                    Divider()
                    MapScreen(model: model, searchKey: besideSearchKey)
                        .onKeyPress(.escape, phases: .down) { _ in leaveBeside() }
                        .coverProbe(beside)
                        .frame(width: CGFloat(layers.besideWidth))
                        .background(Color.black)
                        .accessibilityElement(children: .contain)
                }
            }
            .onChange(of: layers.place, initial: true) { _, place in
                // In front, it stays as it was: how the map got there
                if place != .inFront { cameFromBeside = place == .beside }
            }
            // As the screen comes too, as the player may have closed the map over another game since
            .onChange(of: Reading(place: layers.place, besideOff: besideOff), initial: true) { _, now in
                model.shows(now.place, in: window, besideOff: now.besideOff)
            }
            .onAppear { model.shows(layers.place, in: window, besideOff: besideOff) }
            .onDisappear { model.gone(window) }
            .onChange(of: layers.cutOut, initial: true) { _, cut in model.textBehind = cut }
            .preference(key: MapFitsBeside.self, value: layers.fits)
        }
    }

    /// Escape in the map beside the text, as from the text's search
    private func leaveBeside() -> KeyPress.Result {
        // Those have it first, as has what is over the screen, and text still being composed, as in Japanese, its
        // candidates
        let composing = (beside.typingInWindow as? UITextInput)?.markedTextRange != nil
        guard !escapeTaken, !beside.covered, model.rooms.linking == nil, !composing else { return .ignored }
        model.rooms.closeSearch()
        toInputLine()
        return .handled
    }

    private var besideOff: Bool { placement.besideHidden || !besideText || scriptMapper }

    private func consoleArea(_ layers: MapLayers) -> some View {
        let style = TextBehindMapStyle(model: model, foreground: foreground, background: background)
        let inFront = layers.place == .inFront
        return GeometryReader { geometry in
            let area = PxRect(0, 0, Double(geometry.size.width), Double(geometry.size.height))
            ZStack(alignment: .topLeading) {
                (layers.textBehind ? style.under : Self.color(background))
                    .accessibilityHidden(true)
                if layers.mapBehind {
                    MapBehindTextView(model: model, foreground: foreground, background: background)
                }
                console
                    .transformEnvironment(\.consoleSeen) { seen in
                        if inFront, !layers.textBehind { seen = false }
                    }
                    .opacity(inFront ? (layers.textBehind ? Double(min(textShown, style.alpha)) : 0) : 1)
                    .allowsHitTesting(!inFront)
                    .accessibilityHidden(inFront)
                if layers.corner, hasRooms,
                    let corner = MapCorner.ofAppMap(area: area, others: windows.map(Self.rect), scale: 1)
                {
                    MapCornerView(
                        model: model, corner: corner, console: area,
                        onOpen: { placement = placement.toggled(fits: layers.fits) }, onHide: hideCorner)
                }
                if inFront {
                    inFrontMap(layers)
                }
            }
            .clipped()
            .onChange(
                of: AskKey(size: geometry.size, scale: displayScale, asks: layers.asksAtConsole), initial: true
            ) { _, key in
                if key.asks { model.ask(size: key.size, scale: key.scale) }
            }
        }
        .onChange(of: style.alpha, initial: true) { old, new in
            // Fainter at once, as easing down would leave the map's rooms too faint over the new frame for a moment
            if new < textShown || old == new {
                textShown = new
            } else {
                withAnimation(.easeInOut(duration: 0.3)) { textShown = new }
            }
        }
    }

    private func inFrontMap(_ layers: MapLayers) -> some View {
        // An iPad turned or a window's new size, not the player, put it there: the line under it goes on being typed
        MapScreen(model: model, takesFocus: !(cameFromBeside && typing), focusRequests: focusRequests)
            // The console under it is hidden from VoiceOver, so it starts again on the map
            .onAppear { AccessibilityNotification.ScreenChanged().post() }
            .background {
                if !layers.textBehind { Color.black }
            }
            .accessibilityElement(children: .contain)
            .accessibilityAction(.escape) { sendBack(layers) }
            .overlay {
                // Escape, as Back on Android: a button no one sees, for its key command alone
                Button {
                    sendBack(layers)
                } label: {
                    Text(.appMapSendBack)
                }
                .keyboardShortcut(.cancelAction)
                // An exit waiting for its room has Escape for its own Cancel (ExitLinkBanner), and an open search bar
                // for its close
                .disabled(model.rooms.linking != nil || escapeTaken)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
            }
    }

    private func sendBack(_ layers: MapLayers) {
        if layers.place == .inFront { placement = placement.toggled(fits: layers.fits) }
    }

    // The empty frame of a profile with no rooms shows no corner
    private var hasRooms: Bool {
        guard let view = model.mover.view else { return false }
        return !view.rooms.isEmpty
    }

    private static func rect(_ rect: CGRect) -> PxRect {
        PxRect(Double(rect.minX), Double(rect.minY), Double(rect.width), Double(rect.height))
    }

    private static func color(_ rgb: Int) -> Color {
        Color(red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
}

/// Where the map is to be read, and whether something other than the screen's width keeps it from beside the text
private struct Reading: Equatable {
    let place: MapPlace
    let besideOff: Bool
}

/// The console's size and the screen's scale the engine is asked for the map at, while asks
private struct AskKey: Equatable {
    let size: CGSize
    let scale: CGFloat
    let asks: Bool
}

/// Whether the map fits beside the text on the game screen (MapLayers.fits), from GameMapLayers to the title bar's
/// MapToggleButton, which the game screen reads it for with onPreferenceChange
struct MapFitsBeside: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = nextValue()
    }
}

/// The title bar's map button: brings the map to the front, or beside the text where it fits there (fits, from
/// MapFitsBeside), and puts it away again (MapPlacement.toggled). Read as "Map", selected while the map is out.
struct MapToggleButton: View {
    @Binding var placement: MapPlacement
    let fits: Bool

    var body: some View {
        let open = placement.place(fits: fits) != .none
        // A toggle, not a button with the selected trait: the title bar turns both into bar button items, which keep a
        // toggle's state as their selected state but drop a trait added to a button. Set only to what it is not, so a
        // second set of the same value cannot put the map away again.
        Toggle(
            isOn: Binding(
                get: { open },
                set: { if $0 != (placement.place(fits: fits) != .none) { placement = placement.toggled(fits: fits) } })
        ) {
            Label {
                Text(.appMapShow)
            } icon: {
                Image(systemName: open ? "map.fill" : "map")
            }
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44)
        }
        .toggleStyle(.button)
        .help(Text(.appMapShow))
        // No key of its own: desktop's Command-M is iPadOS's Minimize, and Alt+M types "µ"; the game menu has the map
    }
}
