import MudletCore
import SwiftUI

/// The first screen: the games open, a tap showing one; the player's games, a tap connecting one; and below them the
/// games Mudlet's connection dialog offers that the player has no profile for ("More games"), a tap adding and
/// connecting one, each hidden by a swipe, which Undo takes back, with the hidden ones listed again on demand. Once a
/// profile named after a listed game is deleted, it says the game stays in the list. A profile's .zip dropped on it is
/// offered for import (`profileFileDrop`).
struct ProfileListView: View {
    let engine: AppEngine
    let games: [ListedGame]
    /// Whether it is a column beside the games, as in an iPad's wide window, whose bar has less room: Import and Help
    /// are then in a menu, or its title would be cut
    let isColumn: Bool
    /// The game shown beside the list, marked as chosen in it
    let front: String?
    /// The window the list is in, which is to show the game a tap here opens, once it is open
    let window: UUID
    /// Shows the game of that name, open already: an open game's row's, or the one the editor opened
    let open: (String) -> Void
    /// Closes the open game of that name, as the switcher's Close does, so the game shown next says it is a switch
    let close: (String) throws -> Void

    @State private var hidden = HiddenGames()
    @State private var listingHidden = false
    @State private var details: ListedGame?
    /// The listed game whose details' Connect was chosen, connected once its sheet is gone
    @State private var connectingFromDetails: ListedGame?
    /// The game just hidden, whose Undo shows below the list until `used()` or the game is shown again: with no time
    /// limit, as one would cut a VoiceOver or Switch Control player short
    @State private var justHidden: String?
    /// The open game whose close waits for the player to confirm it
    @State private var closing: String?
    @AccessibilityFocusState private var gameFocus: OpenGameFocus?
    /// Where VoiceOver goes once the last open game closes, its section going with it
    @AccessibilityFocusState private var profileFocus: String?
    @State private var editing: EditorTarget?
    /// The game the editor opened, shown once its sheet is gone
    @State private var openedFromEditor: String?
    @State private var deleting: Profile?
    /// The listed game just added that still loads, for the list to scroll to
    @State private var added: String?
    @State private var refusal: String?
    @State private var showingSelfTest = false
    @State private var showingRemote = false
    @FocusState private var focusedRow: ListRow?
    /// Where the last arrow sent the focus, until it lands, so a key held down goes on from there
    @State private var pendingRow: ListRow?
    @State private var showingSettings = false
    @State private var showingAbout = false
    @State private var cover = CoverProbe()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var importing = false
    @Environment(ProfileTransfers.self) private var transfers

    private var addresses: [ProfileAddress] {
        engine.profiles.map { ProfileAddress(name: $0.name, host: $0.host, port: $0.port) }
    }

    private var offered: [ListedGame] { ListedGames.offered(games, profiles: addresses) }

    /// The listed game whose profile the player just deleted, which the list says stays in it
    private var stayed: ListedGame? {
        engine.deleted.flatMap { ListedGames.stays(deleted: $0, games: games, profiles: addresses) }
    }

    private var hiddenOffered: [ListedGame] { offered.filter { hidden.names.contains($0.name) } }

    /// The rows a hardware keyboard's arrows move between, top to bottom; a game's ⓘ is reached by Tab
    private var keyRows: [ListRow] {
        engine.openGames.games.map { .open($0.name) }
            + engine.profiles.map { .profile($0.name) }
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
            if let stayed {
                Section {
                    Text(.profileDeletedGameStays(stayed.name))
                }
            }
            if !engine.openGames.games.isEmpty {
                Section {
                    ForEach(engine.openGames.games) { game in
                        openGameRow(game)
                            .id(ListRow.open(game.name))
                    }
                } header: {
                    Text(.gamesTitle)
                        .sectionHeading()
                }
            }
            if !engine.running {
                // An engine that has not started yet, or waits to, has listed no profile: none is no empty list
                Section {
                    Text(.profilesWaiting)
                }
            } else if engine.profiles.isEmpty {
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
            #if REMOTE_PLAY
                Section {
                    Button {
                        showingRemote = true
                    } label: {
                        Text(.remoteTitle)
                    }
                }
            #endif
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
        .onChange(of: added) {
            guard let added else { return }
            withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(ListRow.profile(added), anchor: .center) }
            self.added = nil
        }
        .navigationTitle(Text(.profilesTitle))
        .toolbar {
            if !isColumn {
                ToolbarItem(placement: .topBarLeading) {
                    ProfileImportButton(picking: $importing)
                }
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
                if isColumn {
                    Menu {
                        ProfileImportButton(picking: $importing, hasKey: false)
                        aboutButton
                    } label: {
                        Label {
                            Text(.profilesMore)
                        } icon: {
                            Image(systemName: "ellipsis")
                        }
                    }
                    .help(Text(.profilesMore))
                } else {
                    aboutButton
                        .help(Text(.aboutTitle))
                }
            }
        }
        .background {
            // For its Command-I, which the menu's item might take only while the menu is open. Not seen, and VoiceOver
            // has the menu's
            if isColumn {
                ProfileImportButton(picking: $importing)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
        .settingsScreen(
            isPresented: $showingSettings, settings: engine.settings,
            // Mudlet answers for no other's
            games: engine.games.filter { engine.isLoaded($0.name) }.map(\.settings)
        )
        .aboutScreen(isPresented: $showingAbout, engine: engine)
        // Not under what is presented over this screen, an editor say, which would drop it and leave its flag set
        .focusedSceneValue(\.openAbout, { if !cover.covered { showingAbout = true } })
        .coverProbe(cover)
        .screenReaderOffer(engine: engine)
        .profileFileDrop(transfers)
        .sheet(item: $details, onDismiss: connectFromDetails) { game in
            ListedGameDetail(game: game) { connectingFromDetails = game }
        }
        .sheet(item: $editing, onDismiss: showOpenedFromEditor) { target in
            ProfileEditor(engine: engine, profile: target.profile, listed: games) { openedFromEditor = $0 }
        }
        .onChange(of: transfers.linkShown) {
            // A game a link opened from another app would be behind them; the editor closes itself when nothing in it
            // would be lost
            details = nil
            showingSettings = false
            showingAbout = false
            #if REMOTE_PLAY
                showingRemote = false
            #endif
        }
        // On the list: hung on the row whose swipe asks it, the question did not show on an iPhone
        .confirmationDialog(
            Text(.profileDeleteQuestion(deleting?.name ?? "")),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { profile in
            Button(role: .destructive) {
                if attempt({ try engine.delete(profile.name) }) { sayStays() }
            } label: {
                Text(.profileDelete)
            }
        } message: { _ in
            Text(.profileDeleteMessage)
        }
        .closeGameQuestion($closing) { closeNow($0) }
        .onChange(of: editing?.id) { _, id in
            if id != nil { used() }
        }
        .safeAreaInset(edge: .bottom) {
            if let justHidden {
                HiddenGameUndo(name: justHidden) { undoHide(justHidden) }
            }
        }
        .onChange(of: hidden.names) {
            if let justHidden, !hidden.names.contains(justHidden) { self.justHidden = nil }
        }
        .refusalAlert($refusal)
        .profileImporter(isPresented: $importing)
        #if REMOTE_PLAY
            // The whole screen, as a sheet pulled down by mistake would close the channel to the PC
            .fullScreenCover(isPresented: $showingRemote) {
                NavigationStack {
                    RemotePlayView(remote: engine.remoteGame)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button {
                                showingRemote = false
                            } label: {
                                Text(.close)
                            }
                        }
                    }
                }
            }
        #endif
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

    private var aboutButton: some View {
        Button {
            showingAbout = true
        } label: {
            Label {
                Text(.aboutTitle)
            } icon: {
                Image(systemName: "questionmark.circle")
            }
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
        HStack {
            Button {
                connect(profile.name)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: profile.name)
                        .font(.headline)
                    AddressText(host: profile.host, port: profile.port, tls: profile.tls)
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text(.listedGameConnectHint))
            .accessibilityFocused($profileFocus, equals: profile.name)
            .accessibilityAddTraits(isFront(profile.name) ? .isSelected : [])
            .focused($focusedRow, equals: .profile(profile.name))
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8))
            .hoverEffect(.highlight)
            if engine.awaitsLoad(profile.name) {
                // Shown where the player tapped: the game's screen comes once its profile has loaded
                ProgressView()
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel(Text(.profileOpening(profile.name)))
            } else {
                Button {
                    editing = EditorTarget(profile: profile)
                } label: {
                    Label {
                        Text(.profileEditLabel(profile.name))
                    } icon: {
                        Image(systemName: "pencil")
                    }
                    .labelStyle(.iconTarget)
                }
                .buttonStyle(.borderless)
                .hoverEffect(.highlight)
                .help(Text(.profileEditLabel(profile.name)))
            }
        }
        .swipeActions {
            Button(role: .destructive) {
                askToDelete(profile)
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
                askToDelete(profile)
            } label: {
                Label {
                    Text(.profileDelete)
                } icon: {
                    Image(systemName: "trash")
                }
            }
        }
        .listRowBackground(isFront(profile.name) ? Color(.systemFill) : nil)
    }

    /// Asks first, but for a listed game's profile with nothing to lose, which goes at once as the desktop's Remove
    /// has it: the list offers the game again
    private func askToDelete(_ profile: Profile) {
        guard engine.deleteIfUnused(profile.name, listed: games) else {
            deleting = profile
            return
        }
        sayStays()
    }

    private func sayStays() {
        if let stayed { OpenGameRow.announce(String(localized: .profileDeletedGameStays(stayed.name))) }
    }

    /// The engine's names ignore case, as engine.game's lookup does
    private func isFront(_ name: String) -> Bool {
        front.map { $0.caseInsensitiveCompare(name) == .orderedSame } ?? false
    }

    private func listedRow(_ game: ListedGame, hidden isHidden: Bool = false) -> some View {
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
            if isHidden {
                Button {
                    hidden.show([game.name])
                } label: {
                    Image(systemName: "eye")
                        .imageScale(.large)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text(.listedGameShowLabel(game.name)))
                .help(Text(.listedGameShowLabel(game.name)))
            }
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
                    listedRow(game, hidden: true)
                        .id(ListRow.listed(game.name))
                        .swipeActions {
                            showButton(game)
                        }
                        .contextMenu {
                            showButton(game)
                        }
                }
            }
        }
    }

    private func hideButton(_ game: ListedGame) -> some View {
        Button {
            used()
            hidden.hide(game.name)
            withAnimation(reduceMotion ? nil : .default) { justHidden = game.name }
            OpenGameRow.announce(String(localized: .listedGameHidden(game.name)))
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

    private func openGameRow(_ game: OpenGame) -> some View {
        OpenGameRow(
            game: game,
            state: engine.connectionState(of: game),
            isFront: isFront(game.name),
            bringToFront: {
                let other = !isFront(game.name)
                if engine.setFront(game.name) {
                    // As Android's: bringing another game to the front from here is a switch the player knows of
                    if other { FeatureCallouts.shared.dismiss(.gameSwitching) }
                    used()
                    open(game.name)
                }
            },
            close: {
                OpenGameRow.close(
                    game.name, live: engine.connectionState(of: game).live, asking: $closing, now: closeNow)
            },
            focus: $gameFocus,
            keyFocus: $focusedRow
        )
    }

    /// Closes the game, then gives VoiceOver's focus to the open game that takes its row's place, else the first of
    /// the player's games
    private func closeNow(_ name: String) {
        let names = engine.openGames.games.map(\.name)
        guard attempt({ try close(name) }) else { return }
        if let after = OpenGameRow.focusAfterClosing(name, in: names) {
            gameFocus = .game(after)
        } else {
            profileFocus = engine.profiles.first?.name
        }
        announceGameClosed(name)
    }

    private func undoHide(_ name: String) {
        hidden.show([name])
        withAnimation(reduceMotion ? nil : .default) { justHidden = nil }
    }

    /// The list was used: a game connected, edited, hidden or shown, which ends the delete's notice and the Undo.
    /// Android keeps the delete's notice through a hide; here a hide ends it too, as the two would sit at the list's
    /// top and bottom at once. Android's Undo goes as its snackbar times out.
    private func used() {
        engine.forgetDeleted()
        justHidden = nil
    }

    private func connectFromDetails() {
        if let game = connectingFromDetails {
            connectingFromDetails = nil
            add(game)
        }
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
        // A save refused keeps its reason in the alert, not a connect's to a profile that is not there
        if attempt({
            // Before it is saved: a game that cannot open stays among Mudlet's
            try engine.checkRoom(for: game.name)
            try engine.save(Profile(name: game.name, host: game.host, port: game.port, tls: game.tls), password: nil)
        }) {
            connect(game.name)
            // Its row left More games for the player's games, above; the wait for its load shows there
            if engine.awaitsLoad(game.name) { added = game.name }
        }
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
        // A connect refused at once leaves the Undo and the delete's notice: the list was not used. One the engine
        // refuses later, as it loads, is said by its alert
        attempt {
            _ = try engine.connect(name, from: window)
            used()
        }
    }

    /// Once the editor's sheet is gone: says a delete made in it (its going moves VoiceOver's focus), then shows the
    /// game it opened
    private func showOpenedFromEditor() {
        sayStays()
        if let name = openedFromEditor {
            openedFromEditor = nil
            open(name)
        }
    }

    /// Whether the action went through; a refusal's reason goes to the alert
    @discardableResult
    private func attempt(_ action: () throws -> Void) -> Bool {
        do {
            try action()
            return true
        } catch {
            refusal = String(describing: error)
            return false
        }
    }
}

/// What shows below the list once a game is hidden: that it is, and Undo. Not ⌘Z: on an iPad the list stays beside
/// the game, whose input line's own undo that would take.
private struct HiddenGameUndo: View {
    let name: String
    var undo: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { content }
            VStack(alignment: .leading, spacing: 8) { content }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Opaque, as the games' logos scroll by under it: through a material they change what the text is read against.
        // Not the rows' own colour, which a shadow does not set it apart from in the dark
        .background(
            Color(.tertiarySystemGroupedBackground).shadow(.drop(radius: 4)), in: RoundedRectangle(cornerRadius: 12)
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var content: some View {
        Text(.listedGameHidden(name))
            .frame(maxWidth: .infinity, alignment: .leading)
        Button(action: undo) {
            Text(.listedGameHiddenUndo)
                .bold()
        }
    }
}

/// A row of the profile list: a game open, one of the player's games, or one Mudlet lists.
enum ListRow: Hashable {
    /// A game open, by its name
    case open(String)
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
                    if game.summary.isEmpty {
                        AddressText(host: game.host, port: game.port, tls: game.tls)
                            .font(.subheadline)
                    } else {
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
        .accessibilityHint(Text(.listedGameConnectHint))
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
