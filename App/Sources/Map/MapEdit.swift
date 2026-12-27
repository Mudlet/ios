import MudletCore
import SwiftUI

/// What the player can do to the room shown on an edited map, each asked of the map's MapRooms: its details (name,
/// symbol, colour, weight and lock), its exits, a room beside it, where it is, the player placed in it, its area's
/// name, and deleting it after asking. All but placing the player open a sheet.
struct RoomEditActions: View {
    let room: RoomDetails
    let model: AppMapModel

    @State private var sheet: RoomSheet?
    @State private var deleting = false
    @State private var placed = 0

    enum RoomSheet: String, Identifiable {
        case details, exits, add, move, area
        var id: String { rawValue }
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], alignment: .leading, spacing: 8) {
            action(.roomEditProperties) { sheet = .details }
            action(.roomEditExits) { sheet = .exits }
            action(.roomEditAdd) { sheet = .add }
            action(.roomEditMove) { sheet = .move }
            action(.roomEditPlayerHere) {
                if model.run({ () throws(EngineRefusal) in try model.rooms.placePlayer(room.id) }) { placed += 1 }
            }
            .disabled(room.steps == 0)
            action(.roomEditRenameArea) { sheet = .area }
            action(.roomEditDelete, role: .destructive) { deleting = true }
        }
        .sensoryFeedback(.success, trigger: placed)
        // Closed for another room, as a room added beside this one is shown in its place
        .onChange(of: room.id) { _, _ in sheet = nil }
        .putAwayForAGame {
            sheet = nil
            deleting = false
        }
        .sheet(item: $sheet) { which in
            NavigationStack {
                switch which {
                case .details: RoomDetailsSheet(room: room, model: model)
                case .exits: RoomExitsSheet(room: room, model: model)
                case .add: AddRoomSheet(room: room, model: model)
                case .move: MoveRoomSheet(room: room, model: model)
                case .area: RenameAreaSheet(room: room, model: model)
                }
            }
        }
        .confirmationDialog(
            Text(.roomEditDeleteTitle(MapWords.name(of: room))), isPresented: $deleting, titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                model.run { () throws(EngineRefusal) in try model.rooms.delete(room.id) }
            } label: {
                Text(.roomEditDeleteConfirm)
            }
        } message: {
            Text(.roomEditDeleteText)
        }
    }

    private func action(_ label: LocalizedStringResource, role: ButtonRole? = nil, perform: @escaping () -> Void)
        -> some View
    {
        Button(role: role, action: perform) {
            Text(label)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
    }
}

/// The room's and its exits' names in words, as the map shows them
enum MapWords {
    /// The room's own name, or its number where it has none
    static func name(of room: RoomDetails) -> String {
        room.name.isEmpty ? String(localized: .roomUnnamed(room.id)) : room.name
    }

    /// The room an exit leads to, by name, or by number where it has none
    static func destination(of exit: RoomExitInfo) -> String {
        exit.toName.isEmpty ? String(localized: .roomUnnamed(exit.to)) : exit.toName
    }

    /// A way in words: one of the twelve, or a special exit's own command
    static func way(_ direction: String) -> String {
        RoomCard.way(direction).map { String(localized: $0) } ?? direction
    }
}

/// While an exit waits for the room it leads to: which way it goes, read out as it comes, and a button that cancels it
struct ExitLinkBanner: View {
    let exit: MapRooms.ExitLink
    let model: AppMapModel
    @Environment(\.escapeTaken) private var escapeTaken

    var body: some View {
        HStack {
            Text(.roomEditLinkPrompt(MapWords.way(exit.direction)))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHint(Text(.roomEditLinkHint))
            Button {
                model.rooms.pickExitRoom(nil)
            } label: {
                Text(.roomEditCancel)
                    .frame(minHeight: 44)
            }
            .keyboardShortcut(escapeTaken ? nil : KeyboardShortcut.cancelAction)
        }
        .padding(.horizontal)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .preference(key: MapTakesEscape.self, value: true)
        .onAppear {
            AccessibilityNotification.Announcement(String(localized: .roomEditLinkPrompt(MapWords.way(exit.direction))))
                .post()
        }
    }
}

/// ways laid out as a compass, each a button that calls pick, those not enabled greyed
private struct DirectionGrid: View {
    let ways: [[String?]]
    var enabled: (String) -> Bool = { _ in true }
    let pick: (String) -> Void

    var body: some View {
        // West on the left in every language, as the map draws it
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(ways.indices, id: \.self) { row in
                GridRow {
                    ForEach(ways[row].indices, id: \.self) { column in
                        if let way = ways[row][column] {
                            Button {
                                pick(way)
                            } label: {
                                Text(verbatim: MapWords.way(way))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!enabled(way))
                        } else {
                            Color.clear
                                .gridCellUnsizedAxes([.horizontal, .vertical])
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// A field with its name beside it, or over it at the largest text sizes: a text field shows its own only while it is
/// empty, and VoiceOver reads what is in it alone
extension View {
    @ViewBuilder func probeLabel(_ label: Text) -> some View {
        if ProcessInfo.processInfo.environment["MUDLET_NAMELESS"] != nil { self } else { accessibilityLabel(label) }
    }
}

private struct NamedField: View {
    let name: LocalizedStringResource
    @Binding var text: String
    let prompt: Text?

    init(_ name: LocalizedStringResource, text: Binding<String>, prompt: Text? = nil) {
        self.name = name
        _text = text
        self.prompt = prompt
    }

    var body: some View {
        LabeledContent {
            TextField(text: $text, prompt: prompt) { Text(name) }
                .probeLabel(Text(name))
        } label: {
            // The field says it
            Text(name).accessibilityHidden(true)
        }
    }
}

/// The room's name, symbol, colour, weight and lock, saved as one editRoom of what changed
struct RoomDetailsSheet: View {
    let room: RoomDetails
    let model: AppMapModel

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var symbol: String
    @State private var weight: String
    @State private var locked: Bool
    @State private var env: Int
    @State private var envsRefused = false
    /// The room as this opened: a script may change it meanwhile
    @State private var opened: RoomDetails

    init(room: RoomDetails, model: AppMapModel) {
        self.room = room
        self.model = model
        _name = State(initialValue: room.name)
        _symbol = State(initialValue: room.symbol)
        _weight = State(initialValue: String(room.weight))
        _locked = State(initialValue: room.locked)
        _env = State(initialValue: room.env)
        _opened = State(initialValue: room)
    }

    private var changed: Bool {
        name != opened.name || symbol != opened.symbol || weight != String(opened.weight) || locked != opened.locked
            || env != opened.env
    }

    var body: some View {
        let weightValue = Int(weight).flatMap { $0 >= 1 ? $0 : nil }
        Form {
            SheetRefusal(model: model)
            NamedField(.roomEditName, text: $name)
            NamedField(.roomEditSymbol, text: $symbol)
            Section {
                NamedField(.roomEditWeight, text: $weight)
                    .keyboardType(.numberPad)
            } footer: {
                // Wrong is told by a symbol and VoiceOver's reading too, not by red alone
                Label {
                    Text(.roomEditWeightHint)
                } icon: {
                    if weightValue == nil {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .accessibilityLabel(Text(.roomEditWeightWrong))
                    }
                }
                .foregroundStyle(weightValue == nil ? Color.red : Color.primary)
            }
            Toggle(isOn: $locked) { Text(.roomEditLocked) }
            Section {
                if let envs = model.rooms.envs {
                    EnvPalette(envs: MapEditing.envs(envs, for: room), selected: $env)
                } else if envsRefused {
                    // The room's own colour still to keep, its refusal shown above
                    EnvPalette(envs: MapEditing.envs([], for: room), selected: $env)
                } else {
                    Text(.roomEditEnvsLoading)
                }
            } header: {
                Text(.roomEditEnv).sectionHeading()
            }
        }
        .navigationTitle(Text(verbatim: MapWords.name(of: room)))
        .navigationBarTitleDisplayMode(.inline)
        .staysForAGame(typed: changed)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Text(.roomEditCancel)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    guard
                        let edit = MapEditing.details(
                            of: room, name: name, symbol: symbol, env: env, weight: weightValue, locked: locked)
                    else {
                        dismiss()
                        return
                    }
                    if model.run({ () throws(EngineRefusal) in try model.rooms.edit(room.id, edit: edit) }) {
                        dismiss()
                    }
                } label: {
                    Text(.roomEditSave)
                }
                .disabled(weightValue == nil)
            }
        }
        .onAppear {
            // The map's refusal from before is not this sheet's, and the envs' own refusal is
            model.refusal = nil
            envsRefused = !model.run { () throws(EngineRefusal) in try model.rooms.askEnvs() }
        }
    }
}

/// The environments as swatches of their colours, the one selected marked, each read as its number
private struct EnvPalette: View {
    let envs: [MapEnvInfo]
    @Binding var selected: Int

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], spacing: 4) {
            ForEach(envs, id: \.env) { item in
                let picked = item.env == selected
                Button {
                    selected = item.env
                } label: {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(MapInfoBox.color(item.color) ?? .gray)
                        .frame(minWidth: 44, minHeight: 44)
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(picked ? Color.accentColor : Color.secondary, lineWidth: picked ? 3 : 1)
                        }
                        .overlay {
                            if picked {
                                Image(systemName: "checkmark")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                    .shadow(radius: 1)
                            }
                        }
                }
                .buttonStyle(ReachedByKeys())
                .buttonStyle(.plain)
                .accessibilityLabel(Text(.roomEditEnvItem(item.env)))
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// The room's exits by way: one picked leads to a room given by its number or found by its name, or tapped on the map
/// next, with the exit back too or not, and an exit there is locked, unlocked or removed. Each closes it as the engine
/// takes it; a refusal shows in it (SheetRefusal).
struct RoomExitsSheet: View {
    let room: RoomDetails
    let model: AppMapModel

    @Environment(\.dismiss) private var dismiss
    @State private var way: String?
    @State private var to = ""
    /// The room the way picked led to as it was picked
    @State private var led = ""
    @State private var bothWays = true
    @State private var found: RoomList?

    // How long the typing of a room's name pauses before it is looked for, and how many of the rooms found are listed
    private static let searchDelay = Duration.milliseconds(300)
    private static let shown = 5

    /// With the exit that way picked already, for the tests
    init(room: RoomDetails, model: AppMapModel, way: String? = nil) {
        self.room = room
        self.model = model
        let led = room.exits.first { $0.direction == way }.map { String($0.to) } ?? ""
        _way = State(initialValue: way)
        _to = State(initialValue: led)
        _led = State(initialValue: led)
    }

    var body: some View {
        let exits = Dictionary(room.exits.map { ($0.direction, $0) }, uniquingKeysWith: { first, _ in first })
        let toRoom = MapEditing.roomNumber(to)
        Form {
            SheetRefusal(model: model)
            Section {
                ExitGrid(exits: exits, chosen: way) { picked in
                    way = picked
                    led = exits[picked].map { String($0.to) } ?? ""
                    to = led
                }
            }
            if let picked = way {
                let exit = exits[picked]
                Section {
                    Text(exitText(exit, way: picked))
                    NamedField(.roomEditExitTo, text: $to, prompt: Text(.roomEditExitToHint))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if let found, MapEditing.searchesByName(to) {
                        ForEach(found.rooms.prefix(Self.shown), id: \.id) { match in
                            Button {
                                to = String(match.id)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(
                                        verbatim: match.name.isEmpty
                                            ? String(localized: .roomUnnamed(match.id)) : match.name
                                    )
                                    .bold()
                                    Text(.roomPlace(match.area, match.id))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        if found.rooms.isEmpty {
                            Text(.mapSearchNone(to.trimmingCharacters(in: .whitespaces)))
                        }
                    }
                    Toggle(isOn: $bothWays) { Text(.roomEditBothWays) }
                }
                Section {
                    Button {
                        guard let toRoom else { return }
                        if model.run({ () throws(EngineRefusal) in
                            try model.rooms.setExit(room.id, direction: picked, to: toRoom, bothWays: bothWays)
                        }) {
                            dismiss()
                        }
                    } label: {
                        Text(.roomEditExitSet)
                    }
                    .disabled(toRoom == nil)
                    Button {
                        model.rooms.pickExitRoom(
                            MapRooms.ExitLink(room: room.id, direction: picked, bothWays: bothWays))
                        dismiss()
                    } label: {
                        Text(.roomEditExitPick)
                    }
                    if let exit {
                        Button {
                            if model.run({ () throws(EngineRefusal) in
                                try model.rooms.lockExit(room.id, direction: picked, locked: !exit.locked)
                            }) {
                                dismiss()
                            }
                        } label: {
                            Text(exit.locked ? LocalizedStringResource.roomEditExitUnlock : .roomEditExitLock)
                        }
                        Button(role: .destructive) {
                            if model.run({ () throws(EngineRefusal) in
                                try model.rooms.setExit(room.id, direction: picked, to: 0, bothWays: bothWays)
                            }) {
                                dismiss()
                            }
                        } label: {
                            Text(.roomEditExitRemove)
                        }
                    }
                }
            }
        }
        .navigationTitle(Text(.roomEditExitsTitle(MapWords.name(of: room))))
        .navigationBarTitleDisplayMode(.inline)
        .staysForAGame(typed: to != led)
        .onAppear { model.refusal = nil }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Text(.roomEditCancel)
                }
            }
        }
        .task(id: to) {
            guard MapEditing.searchesByName(to) else {
                found = nil
                return
            }
            try? await Task.sleep(for: Self.searchDelay)
            await model.engine.untilFree()
            guard !Task.isCancelled else { return }
            let text = to.trimmingCharacters(in: .whitespaces)
            do throws(EngineRefusal) {
                found = try model.engine.findRooms(text)
            } catch {
                found = nil
                model.refusal = error.reason
            }
        }
    }

    private func exitText(_ exit: RoomExitInfo?, way: String) -> LocalizedStringResource {
        guard let exit else { return .roomEditNoExit(MapWords.way(way)) }
        let name = MapWords.destination(of: exit)
        return exit.locked ? .roomExitLocked(MapWords.way(way), name) : .roomExit(MapWords.way(way), name)
    }
}

/// The room's exits as a compass: a way with an exit is filled and names the room it leads to, after a lock where
/// locked; one with none is outlined with a plus, so they differ by more than colour. VoiceOver reads where each
/// leads, or that it has none; the one chosen is selected.
private struct ExitGrid: View {
    let exits: [String: RoomExitInfo]
    let chosen: String?
    let pick: (String) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Where a compass has no room for its words, in large text or a longer language, the ways go one under another
        if dynamicTypeSize.isAccessibilitySize {
            list
        } else {
            if ProcessInfo.processInfo.environment["MUDLET_NAMELESS"] != nil {
                compass
            } else {
                ViewThatFits(in: .horizontal) {
                    compass
                    list
                }
            }
        }
    }

    private var list: some View {
        VStack(spacing: 4) {
            ForEach(MapEditing.exitWays.flatMap { $0.compactMap { $0 } }, id: \.self) { way in
                cell(way)
            }
        }
        .buttonStyle(.borderless)
    }

    private var compass: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(MapEditing.exitWays.indices, id: \.self) { row in
                GridRow {
                    ForEach(MapEditing.exitWays[row].indices, id: \.self) { column in
                        if let way = MapEditing.exitWays[row][column] {
                            cell(way, wordWhole: ProcessInfo.processInfo.environment["MUDLET_NAMELESS"] == nil)
                        } else {
                            Color.clear
                                .gridCellUnsizedAxes([.horizontal, .vertical])
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .buttonStyle(.borderless)
        // West on the left in every language, as the map draws it
        .environment(\.layoutDirection, .leftToRight)
    }

    /// wordWhole keeps the way's word on one line, as wide as it needs
    private func cell(_ way: String, wordWhole: Bool = false) -> some View {
        let exit = exits[way]
        let picked = way == chosen
        return Button {
            pick(way)
        } label: {
            VStack(spacing: 2) {
                Text(verbatim: MapWords.way(way))
                    .fontWeight(exit != nil ? .bold : .regular)
                    .fixedSize(horizontal: wordWhole, vertical: false)
                if let exit {
                    HStack(spacing: 2) {
                        if exit.locked { Image(systemName: "lock.fill").imageScale(.small) }
                        Text(verbatim: MapWords.destination(of: exit))
                            .font(.caption)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    }
                    // A room's long name is cut rather than count in whether the compass fits
                    .frame(minWidth: 0, idealWidth: wordWhole ? 0 : nil, maxWidth: .infinity)
                } else {
                    Image(systemName: "plus").imageScale(.small)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(4)
            .background(
                exit != nil ? Color.accentColor.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(picked ? Color.accentColor : Color.secondary, lineWidth: picked ? 3 : 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(reading(exit, way: way)))
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    }

    private func reading(_ exit: RoomExitInfo?, way: String) -> LocalizedStringResource {
        guard let exit else { return .roomEditNoExitReading(MapWords.way(way)) }
        let name = MapWords.destination(of: exit)
        return exit.locked
            ? .roomEditExitReadingLocked(MapWords.way(way), name) : .roomEditExitReading(MapWords.way(way), name)
    }
}

/// A new room beside this one, a way no exit goes yet; it shows once the engine makes it
private struct AddRoomSheet: View {
    let room: RoomDetails
    let model: AppMapModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let taken = Set(room.exits.map(\.direction))
        ScrollView {
            SheetRefusal(model: model)
                .padding(.horizontal)
            DirectionGrid(ways: MapEditing.placeWays, enabled: { !taken.contains($0) }) { way in
                if model.run({ () throws(EngineRefusal) in try model.rooms.addRoom(room.id, direction: way) }) {
                    dismiss()
                }
            }
            .padding()
        }
        .navigationTitle(Text(.roomEditAddTitle(MapWords.name(of: room))))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.refusal = nil }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Text(.roomEditCancel)
                }
            }
        }
    }
}

/// The room moved one place at a time, where it then is read out after each; a drag of the room on the map moves it at
/// once
private struct MoveRoomSheet: View {
    let room: RoomDetails
    let model: AppMapModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // The room as the engine last gave it, as each move shows it anew
        let shown = model.rooms.room ?? room
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SheetRefusal(model: model)
                Text(.roomEditPosition(shown.x, shown.y, shown.z))
                DirectionGrid(ways: MapEditing.placeWays) { way in
                    guard let place = MapEditing.moved(shown, way: way) else { return }
                    model.run { () throws(EngineRefusal) in
                        try model.rooms.edit(shown.id, edit: RoomEdit(position: place))
                    }
                }
                Text(.roomEditMoveHint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .onChange(of: RoomEdit.Position(x: shown.x, y: shown.y, z: shown.z)) { _, _ in
            AccessibilityNotification.Announcement(String(localized: .roomEditPosition(shown.x, shown.y, shown.z)))
                .post()
        }
        .navigationTitle(Text(.roomEditMoveTitle(MapWords.name(of: room))))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.refusal = nil }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    dismiss()
                } label: {
                    Text(.roomEditDone)
                }
            }
        }
    }
}

/// The room's area renamed
struct RenameAreaSheet: View {
    let room: RoomDetails
    let model: AppMapModel

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var opened: String

    init(room: RoomDetails, model: AppMapModel) {
        self.room = room
        self.model = model
        _name = State(initialValue: room.area)
        _opened = State(initialValue: room.area)
    }

    var body: some View {
        let wanted = name.trimmingCharacters(in: .whitespaces)
        Form {
            SheetRefusal(model: model)
            NamedField(.roomEditAreaName, text: $name)
        }
        .navigationTitle(Text(.roomEditRenameAreaTitle))
        .navigationBarTitleDisplayMode(.inline)
        .staysForAGame(typed: name != opened)
        .onAppear { model.refusal = nil }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Text(.roomEditCancel)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    if model.run({ () throws(EngineRefusal) in try model.rooms.renameArea(room.areaId, name: wanted) })
                    {
                        // The areas' menu lists the new name, as Android's asks for them as it opens
                        model.run { () throws(EngineRefusal) in try model.rooms.askAreas() }
                        dismiss()
                    }
                } label: {
                    Text(.roomEditSave)
                }
                .disabled(wanted.isEmpty || wanted == room.area)
            }
        }
    }
}

/// Why the engine refused the sheet's edit, in the sheet, which covers the map where the refusal otherwise shows;
/// VoiceOver hears it as the map tells it. One from before the sheet opened is the map's, cleared as the sheet opens
/// (each sheet's onAppear).
struct SheetRefusal: View {
    let model: AppMapModel

    var body: some View {
        if let refusal = model.refusal {
            Label {
                Text(.mapRefused(refusal))
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .foregroundStyle(.red)
        }
    }
}
