import MudletCore
import SwiftUI

/// The first screen: the player's games, a tap connecting one, and below them the games Mudlet's connection dialog
/// offers that the player has no profile for ("More games"), a tap adding and connecting one, each hidden by a swipe,
/// with the hidden ones listed again on demand.
struct ProfileListView: View {
    let engine: AppEngine
    let games: [ListedGame]
    /// The game shown beside the list, marked as chosen in it
    let front: String?
    /// Shows the game of that name, once it is open
    let open: (String) -> Void

    @State private var hidden = HiddenGames()
    @State private var listingHidden = false
    @State private var details: ListedGame?
    @State private var editing: EditorTarget?
    /// The game the editor opened, shown once its sheet is gone
    @State private var openedFromEditor: String?
    @State private var deleting: Profile?
    @State private var refusal: String?
    @State private var showingSelfTest = false
    @FocusState private var focusedRow: ListRow?
    /// Where the last arrow sent the focus, until it lands, so a key held down goes on from there
    @State private var pendingRow: ListRow?
    @State private var showingSettings = false
    @State private var showingAbout = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var importing = false
    @Environment(ProfileTransfers.self) private var transfers

    private var addresses: [ProfileAddress] {
        engine.profiles.map { ProfileAddress(name: $0.name, host: $0.host, port: $0.port) }
    }

    private var offered: [ListedGame] { ListedGames.offered(games, profiles: addresses) }

    private var hiddenOffered: [ListedGame] { offered.filter { hidden.names.contains($0.name) } }

    /// The rows a hardware keyboard's arrows move between, top to bottom; a game's ⓘ is reached by Tab
    private var keyRows: [ListRow] {
        engine.profiles.map { .profile($0.name) }
            + offered.filter { !hidden.names.contains($0.name) }.map { .listed($0.name) }
            + (hiddenOffered.isEmpty ? [] : [.hiddenToggle])
            + (listingHidden ? hiddenOffered.map { .listed($0.name) } : [])
    }

    var body: some View {
        ScrollViewReader { proxy in
            list(proxy)
        }
    }

    private func list(_ proxy: ScrollViewProxy) -> some View {
        List {
            if engine.profiles.isEmpty {
                Section {
                    Text(.profilesEmpty)
                }
            } else {
                Section {
                    ForEach(engine.profiles, id: \.name) { profile in
                        profileRow(profile)
                            .id(ListRow.profile(profile.name))
                    }
                } header: {
                    Text(.profilesYours)
                        .sectionHeading()
                }
            }
            Section {
                ForEach(offered.filter { !hidden.names.contains($0.name) }) { game in
                    listedRow(game)
                        .id(ListRow.listed(game.name))
                        .swipeActions {
                            hideButton(game)
                        }
                        // A trackpad's or mouse's right click, where a swipe is a finger's
                        .contextMenu {
                            hideButton(game)
                        }
                }
                hiddenGames
            } header: {
                Text(.moreGamesTitle)
                    .sectionHeading()
            }
            #if DEBUG
                // The developers' screen, below the games, as on Android's list in a debug build
                Section {
                    Button {
                        // A game of the player's open under its name stays theirs: Connect would take it over
                        if engine.game(SelfTest.profile) == nil {
                            showingSelfTest = true
                        } else {
                            refusal = String(localized: .selfTestNameTaken)
                        }
                    } label: {
                        Text(.selfTestTitle)
                    }
                }
            #endif
        }
        // iPadOS moves a hardware keyboard's focus between a list's buttons by Tab alone; the arrows walk the games,
        // and Return or Space opens the one focused, as on a list of Android's with a keyboard. With a modifier held
        // the arrow is left to the keys it makes, as ⌘↓ for the game's Jump to newest
        .onKeyPress(.downArrow, phases: [.down, .repeat]) { press in
            press.modifiers.isDisjoint(with: Self.heldKeys) ? moveFocus(by: 1, proxy) : .ignored
        }
        .onKeyPress(.upArrow, phases: [.down, .repeat]) { press in
            press.modifiers.isDisjoint(with: Self.heldKeys) ? moveFocus(by: -1, proxy) : .ignored
        }
        .navigationTitle(Text(.profilesTitle))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                ProfileImportButton(picking: $importing)
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = EditorTarget(profile: nil)
                } label: {
                    Label {
                        Text(.profileAdd)
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
                .keyboardShortcut("n", modifiers: .command)
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .keyboardShortcut(",", modifiers: .command)
                .accessibilityLabel(Text(.profilesSettingsButton))
                .help(Text(.profilesSettingsButton))
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAbout = true
                } label: {
                    Label {
                        Text(.aboutTitle)
                    } icon: {
                        Image(systemName: "questionmark.circle")
                    }
                }
                .help(Text(.aboutTitle))
            }
        }
        .settingsScreen(isPresented: $showingSettings, settings: engine.settings)
        .aboutScreen(isPresented: $showingAbout, engine: engine)
        .focusedSceneValue(\.openAbout, { showingAbout = true })
        .screenReaderOffer(engine: engine)
        .sheet(item: $details) { game in
            ListedGameDetail(game: game)
        }
        .sheet(item: $editing, onDismiss: showOpenedFromEditor) { target in
            ProfileEditor(engine: engine, profile: target.profile) { openedFromEditor = $0 }
        }
        .onChange(of: transfers.linkShown) {
            // A game a link opened from another app would be behind them; the editor closes itself when nothing in it
            // would be lost
            details = nil
            showingSettings = false
            showingAbout = false
        }
        // On the list: hung on the row whose swipe asks it, the question did not show on an iPhone
        .confirmationDialog(
            Text(.profileDeleteQuestion(deleting?.name ?? "")),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { profile in
            Button(role: .destructive) {
                attempt { try engine.delete(profile.name) }
            } label: {
                Text(.profileDelete)
            }
        } message: { _ in
            Text(.profileDeleteMessage)
        }
        .refusalAlert($refusal)
        .profileImporter(isPresented: $importing)
        #if DEBUG
            // The self-test's profile closes with its screen, as nothing else shows it, and the list takes in the
            // profile its Connect saved
            .sheet(isPresented: $showingSelfTest, onDismiss: closeSelfTest) {
                NavigationStack {
                    SelfTestView(selfTest: engine.selfTest, control: engine.control) { engine.selfTestSession }
                    .onAppear { engine.selfTestShown = true }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button {
                                showingSelfTest = false
                            } label: {
                                Text(.close)
                            }
                            .keyboardShortcut(.cancelAction)
                        }
                    }
                }
            }
        #endif
        .onChange(of: addresses, initial: true) {
            hidden.show(ListedGames.hiddenWithProfile(games, profiles: addresses, hidden: hidden.names))
        }
    }

    /// The modifiers a player holds: an arrow key also carries `.numericPad`, as UIKit marks it
    private static let heldKeys: EventModifiers = [.command, .option, .control, .shift]

    /// Moves from the focused game; with the focus on another control (a game's ⓘ, Show hidden games), or none, the
    /// arrow is left to the system
    private func moveFocus(by step: Int, _ proxy: ScrollViewProxy) -> KeyPress.Result {
        let rows = keyRows
        guard let now = [pendingRow, focusedRow].compactMap({ $0 }).first(where: rows.contains),
            let at = rows.firstIndex(of: now), rows.indices.contains(at + step)
        else {
            return .ignored
        }
        let next = rows[at + step]
        // A list makes its rows as they scroll into view, and focus cannot go to a row not made yet
        proxy.scrollTo(next)
        pendingRow = next
        Task {
            focusedRow = next
            // Landed or refused, the arrows go on from the focus the player sees
            if pendingRow == next { pendingRow = nil }
        }
        return .handled
    }

    private func profileRow(_ profile: Profile) -> some View {
        Button {
            connect(profile.name)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: profile.name)
                    .font(.headline)
                Text(verbatim: "\(profile.host):\(profile.port)")
                    .font(.subheadline)
                    .accessibilityLabel(
                        profile.tls
                            ? Text(.addressSpokenSecure(profile.host, String(profile.port)))
                            : Text(.addressSpoken(profile.host, String(profile.port))))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focusedRow, equals: .profile(profile.name))
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8))
        .hoverEffect(.highlight)
        .swipeActions {
            Button(role: .destructive) {
                deleting = profile
            } label: {
                Label {
                    Text(.profileDelete)
                } icon: {
                    Image(systemName: "trash")
                }
            }
            Button {
                editing = EditorTarget(profile: profile)
            } label: {
                Label {
                    Text(.profileEdit)
                } icon: {
                    Image(systemName: "pencil")
                }
            }
        }
        .contextMenu {
            Button {
                editing = EditorTarget(profile: profile)
            } label: {
                Label {
                    Text(.profileEdit)
                } icon: {
                    Image(systemName: "pencil")
                }
            }
            Button(role: .destructive) {
                deleting = profile
            } label: {
                Label {
                    Text(.profileDelete)
                } icon: {
                    Image(systemName: "trash")
                }
            }
        }
        .accessibilityAddTraits(isFront(profile.name) ? .isSelected : [])
        .listRowBackground(isFront(profile.name) ? Color(.systemFill) : nil)
    }

    /// The engine's names ignore case, as engine.game's lookup does
    private func isFront(_ name: String) -> Bool {
        front.map { $0.caseInsensitiveCompare(name) == .orderedSame } ?? false
    }

    private func listedRow(_ game: ListedGame) -> some View {
        HStack(alignment: .top) {
            ListedGameRow(game: game) { add(game) }
                .focused($focusedRow, equals: .listed(game.name))
            Button {
                details = game
            } label: {
                Image(systemName: "info.circle")
                    .imageScale(.large)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(.listedGameInfo(game.name)))
        }
    }

    @ViewBuilder private var hiddenGames: some View {
        if !hiddenOffered.isEmpty {
            Button {
                withAnimation(reduceMotion ? nil : .default) { listingHidden.toggle() }
            } label: {
                if listingHidden {
                    Text(.showFewerGames)
                } else {
                    Text(.showHiddenGames(hiddenOffered.count))
                }
            }
            .focused($focusedRow, equals: .hiddenToggle)
            .id(ListRow.hiddenToggle)
            if listingHidden {
                ForEach(hiddenOffered) { game in
                    listedRow(game)
                        .id(ListRow.listed(game.name))
                        .swipeActions {
                            showButton(game)
                        }
                        .contextMenu {
                            showButton(game)
                        }
                        .accessibilityAction {
                            hidden.show([game.name])
                        } label: {
                            Text(.listedGameShowLabel(game.name))
                        }
                }
            }
        }
    }

    private func hideButton(_ game: ListedGame) -> some View {
        Button {
            hidden.hide(game.name)
        } label: {
            Label {
                Text(.listedGameHide)
            } icon: {
                Image(systemName: "eye.slash")
            }
        }
    }

    private func showButton(_ game: ListedGame) -> some View {
        Button {
            hidden.show([game.name])
        } label: {
            Label {
                Text(.listedGameShow)
            } icon: {
                Image(systemName: "eye")
            }
        }
        .tint(.accentColor)
    }

    /// Saves a profile of the game's name, so Mudlet treats it as that game, as one made from its dialog, and
    /// connects it.
    private func add(_ game: ListedGame) {
        // A folder the engine has not listed yet, as an import's, which a save would write over
        do {
            if let taken = try transfers.taken(game.name) {
                refusal = String(localized: .profileNameTaken(taken))
                return
            }
            // Its passwords are none, never one an earlier profile of the game's name left behind
            guard try transfers.forgetLeftPasswords(game.name) else {
                refusal = String(localized: .profileNewPasswordNotCleared(game.name))
                return
            }
        } catch {
            refusal = ProfileTransfers.why(error)
            return
        }
        var saved = false
        attempt {
            try engine.save(Profile(name: game.name, host: game.host, port: game.port, tls: game.tls), password: nil)
            saved = true
        }
        // A save refused keeps its reason in the alert, not a connect's to a profile that is not there
        if saved { connect(game.name) }
    }

    #if DEBUG
        private func closeSelfTest() {
            engine.selfTestShown = false
            // Only the self-test's own session, never a game of the player's of a like name; one whose open comes
            // later is closed as it opens. Not being open is the one refusal there is to pass over
            if engine.selfTestSession != nil { try? engine.close(SelfTest.profile) }
            // Its Connect made it the engine's front; the game shown is again
            if let front { engine.control.setFront(front) }
            engine.refresh()
        }
    #endif

    private func connect(_ name: String) {
        #if DEBUG
            // Its profile shows on the self-test's screen, not as a game
            if engine.isSelfTest(name) {
                showingSelfTest = true
                return
            }
        #endif
        attempt {
            if try engine.connect(name) != nil {
                open(name)
            }
        }
    }

    private func showOpenedFromEditor() {
        if let name = openedFromEditor {
            openedFromEditor = nil
            open(name)
        }
    }

    private func attempt(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            refusal = String(describing: error)
        }
    }
}

/// A row of the profile list: one of the player's games, or one Mudlet lists.
enum ListRow: Hashable {
    case profile(String)
    case listed(String)
    /// Show hidden games, or Show fewer games
    case hiddenToggle
}

/// Which profile the editor sheet edits: nil for a new one.
struct EditorTarget: Identifiable {
    let id = UUID()
    let profile: Profile?
}

/// A listed game in the list: its logo, its name and the first paragraph of its description, in the game's own words.
struct ListedGameRow: View {
    let game: ListedGame
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            let layout =
                typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                GameLogo(game: game, height: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: game.name)
                        .font(.headline)
                    if !game.summary.isEmpty {
                        Text(verbatim: game.summary)
                            .font(.subheadline)
                            .lineLimit(typeSize.isAccessibilitySize ? 6 : 3)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A plain button draws no pointer hover of its own
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8))
        .hoverEffect(.highlight)
    }
}

/// A game's logo, on white whatever the appearance: most are drawn for a light background. It says nothing the name
/// beside it does not, so VoiceOver skips it.
struct GameLogo: View {
    let game: ListedGame
    let height: CGFloat

    var body: some View {
        Group {
            if let url = ListedGames.iconURL(of: game), let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityHidden(true)
            } else {
                Color.clear
            }
        }
        .frame(width: height * 4, height: height)
        .padding(4)
        .background(.white, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
    }
}
