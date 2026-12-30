import MudletCore
import SwiftUI
import UIKit

/// The app's map in front of the console: a search for rooms with the zoom buttons and the map files menu beside it,
/// the map's download and map file under way or how they ended (MapTransfers), the map (MapCanvas) with its map info
/// over its top and, while no map is drawn, the map the game offers in its middle (MapOffer), and at its bottom why the
/// engine refused a request, the area and level shown with the button that centres the map on the player while it does
/// not follow them, and the room picked (RoomCard): under the map where the search found it, and on a phone on its side
/// over a side of the app's map. It asks the engine for the map at its own size, at the screen's scale. With takesFocus
/// the map takes the keyboard's focus as it shows (MapCanvas). The searchKey goes to the search, Command-= and Command--
/// zoom, and Command-L centres the map on the player. At regular width the search's results, and the room card but on a
/// phone on its side, keep to the leading side, as Maps' cards do. Without transfers, as a script's mapper on a page of
/// the dock, as Android's: no map files menu, MapTransfers or MapOffer, which are the app's map's.
struct MapScreen: View {
    let model: AppMapModel
    var takesFocus = false
    /// And takes a hardware keyboard from the field typed in under it, as the player brought it there
    var takesKeys = false
    /// Each gives the map a hardware keyboard's focus
    var focusRequests = 0
    var transfers = true
    /// The search's key: beside the console, whose own search has Command-F, another, or none while the profile binds it
    var searchKey: KeyboardShortcut? = KeyboardShortcut("f", modifiers: .command)

    @State private var searchText = ""
    /// Each time a hardware keyboard goes from the search to the rooms it found
    @State private var goesToFound = 0
    /// And from one of them, picked, to the map
    @State private var goesToMap = 0
    /// Whether the card of the room shown is under the map rather than over it: one the search found, which the map has
    /// in its middle, where the card would cover it. Not that of a room tapped, as the map would move under the finger,
    /// between the taps of a double tap say
    @State private var cardUnderMap = false
    /// The height that card came up with, which it keeps for the rooms tapped since, for the same reason: until another
    /// is found, editing begins or ends, or its room or the text's size changes
    @State private var cardHeight = CardHeight()
    /// Whether the card is over a side of the map, up to as high as it: on a phone on its side half the map's height has
    /// no room for Walk here. Still so on an edited map turned upright, where that card is over the map's bottom
    @State private var cardOverSide = false
    /// Whether that side is the leading one, as the room would be under the card on the trailing one
    @State private var cardLeads = false
    /// The map's, with what is under it
    @State private var mapSize = CGSize.zero
    /// That card's height, which the area's bar is above once the phone is turned upright
    @State private var sideHeight: CGFloat = 0
    /// The map info's over the map, 0 while there is none
    @State private var infoHeight: CGFloat = 0
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let cardWidth: CGFloat? = sizeClass == .regular ? 420 : nil
        // Away while an exit waits for its room, which may be in another area: the area's bar and what asks for the room
        // have the map's width
        let linking = model.rooms.linking != nil && model.frame?.viewOnly == false
        let sideRoom = cardOverSide && !linking ? model.rooms.room : nil
        // Turned upright while the map is edited, that card stays, over the map's bottom as another is
        let low = verticalSizeClass == .compact
        // The map's middle, where a room the search found is, stays clear of it
        let sideWidth = mapSize.width * 0.45
        let besideCard = sideRoom != nil && low ? sideWidth + 8 : 0
        let cardEdge: Edge.Set = cardLeads ? .leading : .trailing
        let underControls = sideRoom != nil && !low ? sideHeight + 8 : 0
        VStack(spacing: 0) {
            MapSearchBar(
                model: model, text: $searchText, files: transfers, searchKey: searchKey,
                onTyping: { goesToFound = 0 }, onDown: goToFound
            ) {
                // Return ends the typing, which leaves the focus nowhere. VoiceOver says how many were found first, which
                // the first of them would cut off
                if !voiceOver { goToFound() }
            }
            // The bars over the map and those on it stop growing where they would leave less than half of it in sight
            .modifier(PhoneBarTextSize())
            if transfers {
                MapTransfers(model: model)
            }
            ZStack(alignment: .topLeading) {
                GeometryReader { whole in
                    let maxCardHeight = whole.size.height / 2
                    let measured = CardHeight.Measured(
                        found: model.found, viewOnly: model.frame?.viewOnly, space: whole.size, typeSize: typeSize)
                    let keptHeight = cardHeight.measured == measured ? cardHeight.height : nil
                    VStack(alignment: .leading, spacing: 0) {
                        GeometryReader { geometry in
                            MapCanvas(
                                model: model, takesFocus: takesFocus, takesKeys: takesKeys,
                                focusRequests: goesToMap + focusRequests
                            )
                            .onAppear { model.ask(size: geometry.size, scale: displayScale) }
                            .onChange(of: geometry.size) { _, size in model.ask(size: size, scale: displayScale) }
                            .onChange(of: displayScale) { _, scale in model.ask(size: geometry.size, scale: scale) }
                            .overlay {
                                if transfers, model.frame == nil, model.download.canDownload {
                                    MapOffer(model: model)
                                }
                            }
                            .overlay(alignment: .bottom) {
                                MapBottom(
                                    model: model, showsRoom: !cardUnderMap && !cardOverSide,
                                    maxCardHeight: maxCardHeight, cardWidth: cardWidth,
                                    height: geometry.size.height - infoHeight, besideCard: besideCard,
                                    cardEdge: cardEdge
                                )
                                .padding(.bottom, underControls)
                            }
                        }
                        if cardUnderMap, let room = model.rooms.room {
                            RoomCard(room: room, model: model)
                                .frame(maxHeight: keptHeight ?? maxCardHeight)
                                .fixedSize(horizontal: false, vertical: true)
                                .onGeometryChange(for: CardHeight.self) {
                                    CardHeight(measured: measured, height: $0.size.height)
                                } action: {
                                    if cardHeight.measured != $0.measured { cardHeight = $0 }
                                }
                                .frame(height: keptHeight, alignment: .top)
                                .frame(maxWidth: cardWidth ?? .infinity)
                                .padding(8)
                        }
                    }
                }
                .onGeometryChange(for: CGSize.self) {
                    $0.size
                } action: {
                    mapSize = $0
                }
                // Both over the map, not beside it in the stack: higher than it, as the card is for a moment after a turn, they
                // would make the stack so high, and the map with it, the card for good
                .overlay(alignment: .top) {
                    // The keyboard leaves a phone on its side no map for it to be over: it would be drawn over the input line
                    if let info = model.frame?.info, !info.lines.isEmpty,
                        verticalSizeClass != .compact || !PadConditions.shared.keyboardUp
                    {
                        MapInfoBox(info: info)
                            // Over the map, of which it hides least on one line
                            .modifier(PhoneBarTextSize(largest: .xxxLarge))
                            .onGeometryChange(for: CGFloat.self) {
                                $0.size.height
                            } action: {
                                infoHeight = $0
                            }
                            .onDisappear { infoHeight = 0 }
                            .allowsHitTesting(false)
                            .accessibilitySortPriority(1)
                            .frame(maxWidth: .infinity, maxHeight: mapSize.height, alignment: .top)
                            .padding(cardEdge, besideCard)
                            .clipped()
                    }
                }
                .overlay(alignment: sideAlignment) {
                    if let sideRoom {
                        // With no height for the button, as with the keyboard up, it would be drawn over the search: the card is
                        // then as low as the map, not away, or the keyboard of a sheet it opened would close that sheet
                        RoomCard(room: sideRoom, model: model, walkStays: low && mapSize.height > 120)
                            .frame(
                                maxWidth: low ? sideWidth : cardWidth ?? .infinity,
                                maxHeight: low ? max(mapSize.height - 16, 0) : mapSize.height / 2
                            )
                            .fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self) {
                                $0.size.height
                            } action: {
                                sideHeight = $0
                            }
                            .padding(8)
                    }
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
        .onChange(of: cardPlace, initial: true) { before, now in
            // On an edited map not as the screen turns or its window changes: a card made anew would close the sheet the
            // room is edited in
            let anew = before.found != now.found || before.ofFound != now.ofFound || before.laidOut != now.laidOut
            guard now.viewOnly != false || anew || before == now || !now.shown else { return }
            cardUnderMap = now.ofFound && now.covers
            cardOverSide = now.low
        }
        // The map's next frame has a room just made, and where a walk or a move took the one shown
        .onChange(of: cardOverSide ? roomPlace : nil, initial: true) { placeCard() }
        .onChange(of: model.rooms.search == nil) { _, closed in
            if closed { goesToFound = 0 }
        }
        .modifier(MapTransferAnnouncements(model: model))
    }

    /// Where the card over a side is: over the map's bottom once the phone is turned upright
    private var sideAlignment: Alignment {
        if verticalSizeClass != .compact { return .bottomLeading }
        return cardLeads ? .topLeading : .topTrailing
    }

    private var roomPlace: MapRoomPlace? {
        model.rooms.room.flatMap { room in model.mover.view?.rooms.first { $0.id == room.id } }
    }

    /// Moves a card over a side to the other only where the room would be under it: each of its exits' buttons shows another
    /// room, and is not to go from under the finger
    private func placeCard() {
        guard cardOverSide, let room = roomPlace, let width = model.frame?.size.width, width > 0 else { return }
        let across = model.mover.shown(room).x / Double(width)
        let fromLeading = direction == .leftToRight ? across : 1 - across
        cardLeads = Self.cardLeads(cardLeads, over: fromLeading)
    }

    /// Whether the card is on the leading side for a room at that part of the map's width, given whether it was
    nonisolated static func cardLeads(_ leads: Bool, over room: Double) -> Bool {
        // A little more than the card's share, for the room's own size
        leads ? room >= 0.49 : room > 0.51
    }

    /// What cardUnderMap and cardOverSide follow
    private var cardPlace: CardPlace {
        // Over a map wide enough it is beside the room, and a phone on its side has no height for both. A script's mapper is
        // drawn at its own size, which would only be shown smaller
        let covers = (sizeClass == .regular ? 420 : mapSize.width) + 8 > mapSize.width / 2
        return CardPlace(
            shown: model.rooms.room != nil, ofFound: model.cardIsOfFound, found: model.found,
            viewOnly: model.frame?.viewOnly, laidOut: mapSize.width > 0,
            covers: covers && mapSize.width > 0 && model.target == .app && verticalSizeClass != .compact,
            low: model.target == .app && verticalSizeClass == .compact)
    }

    /// False where there is none to go to
    @discardableResult
    private func goToFound() -> Bool {
        guard PadConditions.shared.hardwareKeyboard, model.rooms.search?.rooms.isEmpty == false else { return false }
        goesToFound += 1
        return true
    }
}

private struct CardPlace: Equatable {
    let shown: Bool
    let ofFound: Bool
    let found: Int
    let viewOnly: Bool?
    let laidOut: Bool
    let covers: Bool
    /// The app's map on a phone on its side
    let low: Bool
}

/// The height of a room's card, and what it was measured with
private struct CardHeight: Equatable {
    struct Measured: Equatable {
        let found: Int
        let viewOnly: Bool?
        let space: CGSize
        let typeSize: DynamicTypeSize
    }

    var measured: Measured?
    var height: CGFloat = 0
}

/// The search for rooms, and the zoom buttons beside it, with the map files menu unless files is false
private struct MapSearchBar: View {
    let model: AppMapModel
    @Binding var text: String
    let files: Bool
    let searchKey: KeyboardShortcut?
    /// The field has the focus, which is not to go to the rooms then
    let onTyping: () -> Void
    /// A hardware keyboard's down arrow, false where it did nothing
    let onDown: () -> Bool
    let onFound: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @FocusState private var searching: Bool
    @State private var cover = CoverProbe()
    /// What it has across
    @State private var width: CGFloat = 0

    private var squeezed: Bool { verticalSizeClass == .compact && PadConditions.shared.keyboardUp }

    var body: some View {
        // At the accessibility sizes the buttons go in a row under the field, which they would crush beside it, but on a
        // phone on its side, whose keyboard leaves no height for a second row: the input line would be over it. Narrower
        // than 480 points, as beside the console, they would leave the field less than they take
        let stacked = dynamicTypeSize.isAccessibilitySize && !(verticalSizeClass == .compact && width >= 480)
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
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
            // Larger, the symbols of a row are wider than a narrow pane on an iPad
            HStack { buttons }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        // The keyboard leaves a small phone on its side the height of a button for it: the input line would be over more
        .dynamicTypeSize(...(squeezed ? DynamicTypeSize.xxxLarge : .accessibility5))
        .padding(.horizontal, 8)
        .padding(.vertical, squeezed ? 0 : 8)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        // The map under it is black in the light appearance too, where its dark icons would not show; as the rooms found
        // under it
        .background(.regularMaterial)
        .background {
            // Command-F, as a search field takes it in Apple's apps: a button no one sees, for its key command alone. Its
            // title shows in the list of shortcuts. An icon's label, and no size: as text, the background centres it
            // across the bar, where the accessibility audit reads it, unseen, as failing its contrast.
            Button {
                // Not under the settings, say, whose own field would lose the keyboard to one out of sight
                if !cover.covered { searching = true }
            } label: {
                Label {
                    Text(.mapSearchPlaceholder)
                } icon: {
                    Image(systemName: "magnifyingglass")
                }
                .labelStyle(.iconOnly)
            }
            .keyboardShortcut(searchKey)
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var buttons: some View {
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
    /// How high its rows are, for a few to cover no more of the map than they need
    @State private var rowsHeight = Double.infinity
    /// The area the results are filtered to, nil for all
    @State private var area: Int?
    @FocusState private var focused: Int?
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var low: Bool { verticalSizeClass == .compact }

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
        .frame(maxHeight: min(maxHeight, rowsHeight))
        .background(.regularMaterial)
    }

    private var list: some View {
        let areas = self.areas
        return List {
            Section {
                // A phone on its side has no height for it over a room
                if search.more && !low { moreHint }
                if !areas.isEmpty {
                    areaFilter(areas)
                        .dynamicTypeSize(...(low ? DynamicTypeSize.xxxLarge : .accessibility5))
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
                if search.more && low { moreHint }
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
                // Larger, it leaves a phone on its side no height for a room
                .dynamicTypeSize(...(low ? DynamicTypeSize.accessibility1 : .accessibility5))
            }
        }
        .listStyle(.plain)
        .onScrollGeometryChange(for: Double.self) {
            $0.contentSize.height + $0.contentInsets.top + $0.contentInsets.bottom
        } action: {
            // None before the rows are laid out, which at no height they never would be
            if $1 > 0 { rowsHeight = $1 }
        }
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

    private var moreHint: some View {
        Text(.mapSearchMoreHint)
            .font(.footnote)
            .foregroundStyle(.secondary)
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

/// The map's bottom: a refusal, the area and level with the button that centres the map, and with showsRoom the room
/// picked
private struct MapBottom: View {
    let model: AppMapModel
    let showsRoom: Bool
    let maxCardHeight: CGFloat
    let cardWidth: CGFloat?
    /// The map's height under its info
    let height: CGFloat
    /// What a card over a side of the map takes of its width, and the side
    let besideCard: CGFloat
    let cardEdge: Edge.Set
    /// The area's bar's, as it last showed
    @State private var barHeight: CGFloat = 0

    /// Whether the area's bar waits for the keyboard, or a card beside it, to go: in what either leaves of a small phone at
    /// the largest text, it would be over the map info
    private var barYields: Bool {
        // Beside a card a refusal has the bar's room too, as it wraps to more lines there
        if besideCard > 0, model.refusal != nil { return true }
        return (PadConditions.shared.keyboardUp || besideCard > 0) && height < barHeight + 8
    }

    var body: some View {
        VStack(spacing: 8) {
            if let refusal = model.refusal {
                MapRefusal(refusal: refusal, model: model)
                    // Larger, in what the card leaves, it is higher than the map
                    .dynamicTypeSize(...(besideCard > 0 ? DynamicTypeSize.xxxLarge : .accessibility5))
            }
            if let exit = model.rooms.linking, model.frame?.viewOnly == false {
                ExitLinkBanner(exit: exit, model: model)
            }
            HStack(alignment: .bottom) {
                if !barYields, let view = model.mover.view, model.frame != nil {
                    MapPlaceBar(model: model, view: view, overMap: true)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: {
                            barHeight = $0
                        }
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
            .modifier(PhoneBarTextSize())
            if showsRoom, let room = model.rooms.room {
                RoomCard(room: room, model: model)
                    .frame(maxHeight: maxCardHeight)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: cardWidth ?? .infinity)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(8)
        .padding(cardEdge, besideCard)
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

    /// Whether it is over the map, of which two rows hide twice as much
    var overMap = false
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        let above = view.levels.first { $0 > view.level }
        let below = view.levels.last { $0 < view.level }
        ViewThatFits(in: .horizontal) {
            HStack {
                area; levels(above: above, below: below)
            }
            // On a phone a little smaller there before two rows
            if overMap && (width == .compact || height == .compact) {
                HStack {
                    area; levels(above: above, below: below)
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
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
        // Else a menu that opens upward, as this one does, has its first item at its foot, and a map with hundreds of
        // areas opens at the last of them
        .menuOrder(.fixed)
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

    /// A #rrggbb colour; nil for anything else
    nonisolated static func color(_ hex: String, alpha: Double = 1) -> Color? {
        guard hex.count == 7, hex.first == "#", let rgb = Int(hex.dropFirst(), radix: 16) else { return nil }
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
