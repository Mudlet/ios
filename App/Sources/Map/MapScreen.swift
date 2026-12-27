import MudletCore
import SwiftUI
import UIKit

/// The app's map in front of the console: a search for rooms with the zoom buttons and the map files menu beside it,
/// the map's download and map file under way or how they ended (MapTransfers), the map (MapCanvas) with its map info
/// over its top and, while no map is drawn, the map the game offers in its middle (MapOffer), and at its bottom why the
/// engine refused a request, the area and level shown with the button that centres the map on the player while it does
/// not follow them, and the room picked (RoomCard). It asks the engine for the map at its own size, at the screen's
/// scale. With takesFocus the map takes the keyboard's focus as it shows (MapCanvas). Command-F goes to the search,
/// Command-= and Command-- zoom, and Command-L centres the map on the player. At regular width the search's results and
/// the room card keep to the leading side, as Maps' cards do. Without transfers, as a script's mapper on a page of the
/// dock, as Android's: no map files menu, MapTransfers or MapOffer, which are the app's map's.
struct MapScreen: View {
    let model: AppMapModel
    var takesFocus = false
    /// Each gives the map a hardware keyboard's focus
    var focusRequests = 0
    var transfers = true

    @State private var searchText = ""
    /// Each time a hardware keyboard goes from the search to the rooms it found
    @State private var goesToFound = 0
    /// And from one of them, picked, to the map
    @State private var goesToMap = 0
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let cardWidth: CGFloat? = sizeClass == .regular ? 420 : nil
        VStack(spacing: 0) {
            MapSearchBar(
                model: model, text: $searchText, files: transfers, onTyping: { goesToFound = 0 }, onDown: goToFound
            ) {
                // Return ends the typing, which leaves the focus nowhere. VoiceOver says how many were found first, which
                // the first of them would cut off
                if !voiceOver { goToFound() }
            }
            if transfers {
                MapTransfers(model: model)
            }
            ZStack(alignment: .topLeading) {
                GeometryReader { geometry in
                    MapCanvas(model: model, takesFocus: takesFocus, focusRequests: goesToMap + focusRequests)
                        .onAppear { model.ask(size: geometry.size, scale: displayScale) }
                        .onChange(of: geometry.size) { _, size in model.ask(size: size, scale: displayScale) }
                        .onChange(of: displayScale) { _, scale in model.ask(size: geometry.size, scale: scale) }
                        .overlay {
                            if transfers, model.frame == nil, model.download.canDownload {
                                MapOffer(model: model)
                            }
                        }
                        .overlay(alignment: .bottom) {
                            MapBottom(model: model, maxCardHeight: geometry.size.height / 2, cardWidth: cardWidth)
                        }
                }
                if let info = model.frame?.info, !info.lines.isEmpty {
                    MapInfoBox(info: info)
                        .allowsHitTesting(false)
                        .accessibilitySortPriority(1)
                        .frame(maxWidth: .infinity)
                }
                // Read right after the search field they show under, before the map
                if let search = model.rooms.search {
                    RoomResults(model: model, search: search, focusRequests: goesToFound) {
                        // VoiceOver says the room picked, which the map's focus would cut off
                        if PadConditions.shared.hardwareKeyboard && !voiceOver { goesToMap += 1 }
                    }
                    .frame(maxWidth: cardWidth ?? .infinity)
                    .accessibilitySortPriority(2)
                }
            }
        }
        // An exit waiting for its room is the edited map's: a tap on the map viewed only shows a room
        .onChange(of: model.frame?.viewOnly) { _, viewOnly in
            if viewOnly != false { model.rooms.pickExitRoom(nil) }
        }
        .onChange(of: model.rooms.search == nil) { _, closed in
            if closed { goesToFound = 0 }
        }
        .modifier(MapTransferAnnouncements(model: model))
    }

    /// False where there is none to go to
    @discardableResult
    private func goToFound() -> Bool {
        guard PadConditions.shared.hardwareKeyboard, model.rooms.search?.rooms.isEmpty == false else { return false }
        goesToFound += 1
        return true
    }
}

/// The search for rooms, and the zoom buttons beside it, with the map files menu unless files is false
private struct MapSearchBar: View {
    let model: AppMapModel
    @Binding var text: String
    let files: Bool
    /// The field has the focus, which is not to go to the rooms then
    let onTyping: () -> Void
    /// A hardware keyboard's down arrow, false where it did nothing
    let onDown: () -> Bool
    let onFound: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var searching: Bool
    @State private var cover = CoverProbe()

    var body: some View {
        // At the accessibility sizes the buttons go under the field, which they would crush beside it
        let layout =
            dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            TextField(text: $text, prompt: Text(.mapSearchPlaceholder)) {
                Text(.mapSearchPlaceholder)
            }
            .accessibilityLabel(Text(.mapSearchPlaceholder))
            .textFieldStyle(.roundedBorder)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .focused($searching)
            .onChange(of: searching) { if searching { onTyping() } }
            // A held modifier leaves the key to what it makes, a selection say, and text still being composed, as in
            // Japanese, to its candidates
            .onKeyPress(keys: [.downArrow]) { press in
                let composing = (cover.typingInWindow as? UITextInput)?.markedTextRange != nil
                return InputLine.unmodified(press.modifiers) && !composing && onDown() ? .handled : .ignored
            }
            .coverProbe(cover)
            .onSubmit {
                let wanted = text.trimmingCharacters(in: .whitespaces)
                guard !wanted.isEmpty else { return }
                if model.run({ () throws(EngineRefusal) in try model.rooms.find(wanted) }) { onFound() }
            }
            ControlGroup {
                Button {
                    zoom(in: false)
                } label: {
                    Label {
                        Text(.mapZoomOut)
                    } icon: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                }
                .keyboardShortcut("-", modifiers: .command)
                Button {
                    zoom(in: true)
                } label: {
                    Label {
                        Text(.mapZoomIn)
                    } icon: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                }
                .keyboardShortcut("=", modifiers: .command)
            }
            .labelStyle(.iconOnly)
            .fixedSize()
            .disabled(model.frame == nil)
            Toggle(isOn: editing) {
                Label {
                    Text(.mapEdit)
                } icon: {
                    Image(systemName: "pencil")
                }
            }
            .toggleStyle(.iconTarget)
            .disabled(model.frame == nil)
            if files {
                MapFilesMenu(model: model)
            }
        }
        .padding(8)
        .background {
            // Command-F, as a search field takes it in Apple's apps: a button no one sees, for its key command alone. Its
            // title shows in the list of shortcuts. An icon's label, and no size: as text, the background centres it
            // across the bar, where the accessibility audit reads it, unseen, as failing its contrast.
            Button {
                searching = true
            } label: {
                Label {
                    Text(.mapSearchPlaceholder)
                } icon: {
                    Image(systemName: "magnifyingglass")
                }
                .labelStyle(.iconOnly)
            }
            .keyboardShortcut("f", modifiers: .command)
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
        // The map around it is on black in light and dark, where the controls' light colours are lost
        .background(probeAsOnMain ? Color.clear : Color(.systemBackground), ignoresSafeAreaEdges: [])
    }

    // On while the map is edited: it follows the engine's next frame, not the tap
    private var editing: Binding<Bool> {
        Binding {
            model.frame?.viewOnly == false
        } set: { edit in
            model.run { () throws(EngineRefusal) in try model.engine.setMapViewOnly(!edit) }
        }
    }

    private func zoom(in zoomIn: Bool) {
        guard let frame = model.frame else { return }
        model.zoom(in: zoomIn, centre: MapPoint(Double(frame.size.width) / 2, Double(frame.size.height) / 2))
    }
}

/// What the room search found, best first: each room a button that centres the map on it and shows it
struct RoomResults: View {
    let model: AppMapModel
    let search: MapRooms.Search
    /// Each asks for a hardware keyboard's focus on the first room shown
    let focusRequests: Int
    /// The row with the focus goes: a room was picked or walked to, or the search closed
    let onDone: () -> Void
    // Grows with the text, so that as many rooms show at the largest sizes
    @ScaledMetric(relativeTo: .body) private var maxHeight = 360.0
    /// The area the results are filtered to, nil for all
    @State private var area: Int?
    @FocusState private var focused: Int?

    // Fewer areas than this need no filter, as on Android
    private static let filterLeastAreas = 3

    private var areas: [MapAreaInfo] { RoomSearch.roomAreas(search.rooms, least: Self.filterLeastAreas) }
    /// Only while its chip shows: a filter left from a search with more areas hides nothing
    private var picked: Int? { areas.contains { $0.id == area } ? area : nil }
    private var shown: [RoomMatch] { search.rooms.filter { picked == nil || $0.areaId == picked } }

    var body: some View {
        ScrollViewReader { proxy in
            list
                .task(id: focusRequests) {
                    guard focusRequests > 0 else { return }
                    // Once the rows are there, and then the first of them, which a long list drops as it is scrolled
                    guard (try? await Task.sleep(for: .milliseconds(50))) != nil, let first = shown.first
                    else { return }
                    proxy.scrollTo(first.id, anchor: .bottom)
                    guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
                    focused = first.id
                }
        }
        .frame(maxHeight: maxHeight)
        .background(.regularMaterial)
    }

    private var list: some View {
        let areas = self.areas
        return List {
            Section {
                if search.more {
                    Text(.mapSearchMoreHint)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if !areas.isEmpty {
                    areaFilter(areas)
                }
                ForEach(shown, id: \.id) { room in
                    let name = Self.name(of: room)
                    HStack {
                        Button {
                            model.showFound(room.id)
                            onDone()
                        } label: {
                            VStack(alignment: .leading) {
                                Text(marked(room))
                                    .font(.body)
                                Text(place(room))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(ReachedByKeys())
                        .buttonStyle(.plain)
                        .focused($focused, equals: room.id)
                        Button {
                            if model.walk(room.id, name: name) {
                                model.rooms.closeSearch()
                                onDone()
                            }
                        } label: {
                            Label {
                                Text(.mapWalkTo(name))
                            } icon: {
                                Image(systemName: "figure.walk")
                            }
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(ReachedByKeys())
                        .buttonStyle(.borderless)
                        // Nowhere to walk to: the player is there, or there is no way
                        .disabled(room.steps <= 0)
                    }
                }
            } header: {
                HStack {
                    Text(heading)
                    Spacer()
                    Button {
                        model.rooms.closeSearch()
                        onDone()
                    } label: {
                        Label {
                            Text(.mapSearchClose)
                        } icon: {
                            Image(systemName: "xmark")
                        }
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .contentShape(.hoverEffect, Circle())
                    }
                }
            }
        }
        .listStyle(.plain)
        // Each search starts on all areas, as Android's remembers the filter per search
        .onChange(of: search) { _, _ in area = nil }
    }

    private var heading: LocalizedStringResource { Self.heading(for: search) }

    private static func name(of room: RoomMatch) -> String {
        room.name.isEmpty ? String(localized: .roomUnnamed(room.id)) : room.name
    }

    // The room's area and number, and how far it is, left out where there is no way there
    private func place(_ room: RoomMatch) -> LocalizedStringResource {
        room.steps < 0
            ? .roomPlace(room.area, room.id)
            : .roomPlaceSteps(room.area, room.id, String(localized: RoomCard.distance(steps: room.steps)))
    }

    // All areas, then each area the rooms found are in, one picked at a time, read as selected
    private func areaFilter(_ areas: [MapAreaInfo]) -> some View {
        ScrollView(.horizontal) {
            HStack {
                filterButton(Text(.mapSearchAllAreas), picked: area == nil) { area = nil }
                // Not by their numbers, which rooms have too, and the list scrolls to a room by its own
                ForEach(areas, id: \.self) { each in
                    filterButton(Text(verbatim: each.name), picked: area == each.id) {
                        area = area == each.id ? nil : each.id
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func filterButton(_ label: Text, picked: Bool, action: @escaping () -> Void) -> some View {
        if picked {
            Button(action: action) { label.lineLimit(1) }
                .buttonStyle(.borderedProminent)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button(action: action) { label.lineLimit(1) }
                .buttonStyle(.bordered)
        }
    }

    /// How many rooms the search found, or that it found none
    static func heading(for search: MapRooms.Search) -> LocalizedStringResource {
        if search.rooms.isEmpty { return .mapSearchNone(search.text) }
        return search.more ? .mapSearchMore(search.rooms.count) : .mapSearchCount(search.rooms.count)
    }

    // The room's name in bold, the text found in it marked
    private func marked(_ room: RoomMatch) -> AttributedString {
        let name = Self.name(of: room)
        var text = AttributedString(name)
        text.font = .body.bold()
        if let range = RoomSearch.matchRange(name: name, text: search.text),
            let start = AttributedString.Index(range.lowerBound, within: text),
            let end = AttributedString.Index(range.upperBound, within: text)
        {
            // Underlined too, as a colour alone marks nothing for some players
            text[start..<end].backgroundColor = .yellow.opacity(0.4)
            text[start..<end].underlineStyle = .single
        }
        return text
    }
}

/// The map's bottom: a refusal, the area and level with the button that centres the map, and the room picked
private struct MapBottom: View {
    let model: AppMapModel
    let maxCardHeight: CGFloat
    let cardWidth: CGFloat?

    var body: some View {
        VStack(spacing: 8) {
            if let refusal = model.refusal {
                MapRefusal(refusal: refusal, model: model)
            }
            if let exit = model.rooms.linking, model.frame?.viewOnly == false {
                ExitLinkBanner(exit: exit, model: model)
            }
            HStack(alignment: .bottom) {
                if let view = model.mover.view, model.frame != nil {
                    MapPlaceBar(model: model, view: view)
                }
                Spacer(minLength: 0)
                if model.mover.view != nil, model.frame != nil, !model.mover.following {
                    Button {
                        model.run { () throws(EngineRefusal) in try model.mover.followPlayer() }
                    } label: {
                        Label {
                            Text(.mapFollow)
                        } icon: {
                            Image(systemName: "location.fill")
                        }
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .clipShape(Circle())
                    .keyboardShortcut("l", modifiers: .command)
                }
            }
            if let room = model.rooms.room {
                RoomCard(room: room, model: model)
                    .frame(maxHeight: maxCardHeight)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: cardWidth ?? .infinity)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(8)
    }
}

/// Why the engine refused the last request about the map, with a button that puts it away
struct MapRefusal: View {
    let refusal: String
    let model: AppMapModel

    var body: some View {
        HStack {
            Text(.mapRefused(refusal))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                model.refusal = nil
            } label: {
                Label {
                    Text(.mapRefusalDismiss)
                } icon: {
                    Image(systemName: "xmark")
                }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
            }
        }
        .padding(.horizontal)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// The area shown, a menu of the map's areas to show another, and the level shown between the levels above and below
struct MapPlaceBar: View {
    let model: AppMapModel
    let view: MapViewInfo

    var body: some View {
        let above = view.levels.first { $0 > view.level }
        let below = view.levels.last { $0 < view.level }
        ViewThatFits(in: .horizontal) {
            HStack {
                area; levels(above: above, below: below)
            }
            VStack(alignment: .leading) {
                area; levels(above: above, below: below)
            }
        }
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var area: some View {
        Menu {
            if let areas = model.rooms.areas {
                ForEach(areas, id: \.id) { area in
                    Button {
                        model.run { () throws(EngineRefusal) in try model.rooms.showArea(area.id) }
                    } label: {
                        // The area shown is ticked, as a menu marks its choice
                        if area.id == view.area {
                            Label {
                                Text(verbatim: area.name)
                            } icon: {
                                Image(systemName: "checkmark")
                            }
                        } else {
                            Text(verbatim: area.name)
                        }
                    }
                }
            }
        } label: {
            Text(.mapArea(view.areaName))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        // As the layout changes too, while a map file may be on
        .onAppear {
            model.engine.whenFree("areas of \(model.target)") { [model] in
                model.run { () throws(EngineRefusal) in try model.rooms.askAreas() }
            }
        }
    }

    @ViewBuilder
    private func levels(above: Int?, below: Int?) -> some View {
        if view.levels.count > 1 {
            HStack {
                Button {
                    if let below { model.run { () throws(EngineRefusal) in try model.rooms.showLevel(below) } }
                } label: {
                    Label {
                        Text(.mapLevelDown)
                    } icon: {
                        Image(systemName: "chevron.down")
                    }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(below == nil)
                Text(.mapLevel(view.level))
                Button {
                    if let above { model.run { () throws(EngineRefusal) in try model.rooms.showLevel(above) } }
                } label: {
                    Label {
                        Text(.mapLevelUp)
                    } icon: {
                        Image(systemName: "chevron.up")
                    }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(above == nil)
            }
        }
    }
}

/// The frame's map info, as the desktop paints it into the map: each part in the colour, bold and italic the engine
/// gives it, over the box's colour, read as one by VoiceOver
struct MapInfoBox: View {
    let info: MapInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(info.lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line.text)
                    .bold(line.bold)
                    .italic(line.italic)
                    .foregroundStyle(Self.color(line.color) ?? .primary)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Self.color(info.background, alpha: Double(info.backgroundAlpha) / 255) ?? .clear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(.mapInfo(info.lines.map(\.text).joined(separator: ", "))))
    }

    /// Whether the info reads better with black under its box than with white: the engine colours it for the map's own
    /// background, light or dark, which the frame does not say
    nonisolated static func groundIsBlack(for info: MapInfo) -> Bool {
        let least = [0x000000, 0xFFFFFF].map { ground in
            let box = rgb(info.background).map {
                MapBehindText.blend(under: ground, over: $0, alpha: Float(info.backgroundAlpha) / 255)
            }
            return info.lines.compactMap { rgb($0.color) }.map { MapBehindText.contrast($0, box ?? ground) }.min() ?? 0
        }
        return least[0] >= least[1]
    }

    nonisolated private static func rgb(_ hex: String) -> Int? {
        guard hex.count == 7, hex.first == "#" else { return nil }
        return Int(hex.dropFirst(), radix: 16)
    }

    /// A #rrggbb colour; nil for anything else
    nonisolated static func color(_ hex: String, alpha: Double = 1) -> Color? {
        guard let rgb = rgb(hex) else { return nil }
        return Color(
            red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255,
            opacity: alpha)
    }
}

/// What VoiceOver hears of a map as it changes, wherever the map is shown: why the engine refused a request, the room
/// picked, and what a search found
struct MapAnnouncements: ViewModifier {
    let model: AppMapModel

    func body(content: Content) -> some View {
        content
            .onChange(of: model.rooms.search) { _, search in
                guard let search else { return }
                AccessibilityNotification.Announcement(String(localized: RoomResults.heading(for: search))).post()
            }
            // As its reason changes, not at each request refused for it, which held keys and drags send many of
            .onChange(of: model.refusal) { _, refusal in
                guard let refusal else { return }
                var spoken = AttributedString(String(localized: .mapRefused(refusal)))
                spoken.accessibilitySpeechAnnouncementPriority = .high
                AccessibilityNotification.Announcement(spoken).post()
            }
            .onChange(of: model.rooms.room?.id) { _, _ in
                guard let room = model.rooms.room else { return }
                let name = room.name.isEmpty ? String(localized: .roomUnnamed(room.id)) : room.name
                AccessibilityNotification.Announcement(name).post()
            }
    }
}
