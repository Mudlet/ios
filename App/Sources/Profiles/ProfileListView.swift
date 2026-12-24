import MudletCore
import SwiftUI

/// The start screen, for picking up where the player left off, as Android's (`docs/architecture.md`, "The start
/// screen"): the game in front, or while none is open the one last played, large with its Play; the player's other
/// games in short rows, the open ones first; and the games Mudlet's connection dialog offers, that the player has no
/// profile for, on a page behind "Find a game", which is what a player with no games starts on. There a tap adds and
/// connects one, and a swipe hides it, which Undo takes back, with the hidden ones listed again on demand. A profile's
/// .zip dropped on it is offered for import (`profileFileDrop`).
struct ProfileListView: View {
    let engine: AppEngine
    let games: [ListedGame]
    /// Whether it is a column beside the games, as in an iPad's wide window, whose list lays its rows on no cards
    let isColumn: Bool
    /// Whether it is in view, with no game over it nor the list put away beside one
    let inView: Bool
    /// The game shown beside the list, marked as chosen in it
    let front: String?
    /// The window the list is in, which is to show the game a tap here opens, once it is open
    let window: UUID
    /// Shows the game of that name, open already: an open game's row's, or the one the editor opened
    let open: (String) -> Void
    /// Closes the open game of that name, as the switcher's Close does, so the game shown next says it is a switch
    let close: (String) throws -> Void

    @State private var hidden = HiddenGames()
    /// The page the player chose, that of Mudlet's games or their own; nil until they have, and once a game is added
    @State private var findingPicked: Bool?
    @State private var query = ""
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
    @State private var editing: EditorTarget?
    /// The game the editor opened, shown once its sheet is gone
    @State private var openedFromEditor: String?
    @State private var deleting: Profile?
    @State private var refusal: String?
    @State private var showingSelfTest = false
    @State private var showingRemote = false
    @FocusState private var focusedRow: ListRow?
    @FocusState private var searchFocused: Bool
    /// Where the last arrow sent the focus, until it lands, so a key held down goes on from there
    @State private var pendingRow: ListRow?
    @State private var showingSettings = false
    @State private var showingAbout = false
    @State private var cover = CoverProbe()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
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

    /// Mudlet's games in view on their page: all that are not hidden, or those the search finds
    private var found: [ListedGame] {
        ListedGames.search(offered.filter { !hidden.names.contains($0.name) }, for: query)
    }

    /// The hidden ones in view there: a search finds them too
    private var hiddenFound: [ListedGame] {
        searching ? ListedGames.search(hiddenOffered, for: query) : listingHidden ? hiddenOffered : []
    }

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Whether the player has no game yet, of their own or open, as on the app's first start. Not while the engine has
    /// not started, or waits to, which has listed no profile yet
    private var newcomer: Bool {
        engine.running && engine.profiles.isEmpty && engine.openGames.games.isEmpty
    }

    /// Whether the page of Mudlet's games shows rather than the player's own
    private var finding: Bool { newcomer || findingPicked == true }

    private var mine: StartGames {
        StartGames(
            profiles: engine.profiles.map(\.name), open: engine.openGames.games.map(\.name),
            front: engine.openGames.front, opening: engine.profiles.map(\.name).first(where: engine.awaitsLoad),
            lastPlayed: engine.lastPlayed)
    }

    /// The row with the wheel, that of the game a tap is opening
    private var openingRow: ListRow? {
        guard !finding, let name = engine.profiles.map(\.name).first(where: engine.awaitsLoad) else { return nil }
        func isIt(_ other: String) -> Bool { other.caseInsensitiveCompare(name) == .orderedSame }
        if let large = mine.large, isIt(large) { return .large }
        return mine.open.first(where: isIt).map { .open($0) } ?? .profile(name)
    }

    /// The rows a hardware keyboard's arrows move between, top to bottom; a game's buttons beside its own are reached
    /// by Tab
    private var keyRows: [ListRow] {
        let first = StartWay.first.map(ListRow.way)
        let more = StartWay.more.map(ListRow.way)
        var rows: [ListRow] = []
        if finding {
            let welcomes = newcomer && !searching
            if welcomes { rows += first }
            rows += found.map { ListRow.listed($0.name) }
            if !hiddenOffered.isEmpty, !searching { rows.append(.hiddenToggle) }
            rows += hiddenFound.map { ListRow.listed($0.name) }
            if welcomes { rows += more }
        } else {
            let mine = self.mine
            if mine.large != nil { rows.append(.large) }
            rows += mine.open.map(ListRow.open)
            rows += mine.others.map(ListRow.profile)
            if offersGames { rows.append(.find) }
            rows += first + more
        }
        return rows
    }

    /// None until the engine has listed the profiles, as those already added are left out
    private var offersGames: Bool { engine.running && !offered.isEmpty }

    var body: some View {
        ScrollViewReader { proxy in
            screen(proxy)
        }
    }

    /// The player's own games
    private var home: some View {
        let mine = self.mine
        return List {
            notice
            if !engine.running {
                Section {
                    Text(.profilesWaiting)
                }
            }
            if let large = mine.large {
                Section {
                    largeGame(large, isOpen: mine.largeIsOpen)
                        .id(ListRow.large)
                }
            }
            if !mine.open.isEmpty {
                Section {
                    ForEach(engine.openGames.games.filter { mine.open.contains($0.name) }) { game in
                        openGameRow(game)
                            .id(ListRow.open(game.name))
                    }
                } header: {
                    Text(.gamesTitle)
                        .sectionHeading()
                }
            }
            if !mine.others.isEmpty {
                Section {
                    ForEach(engine.profiles.filter { mine.others.contains($0.name) }, id: \.name) { profile in
                        OtherGameRow(
                            name: profile.name, opening: engine.awaitsLoad(profile.name),
                            play: { connect(profile.name) }, edit: { editing = EditorTarget(profile: profile) },
                            keyFocus: $focusedRow
                        )
                        .modifier(profileActions(profile))
                        .id(ListRow.profile(profile.name))
                    }
                } header: {
                    Text(.startOtherGames)
                        .sectionHeading()
                }
            }
            if offersGames {
                Section {
                    FindGameRow(count: offered.count, find: { findingPicked = true }, keyFocus: $focusedRow)
                        .id(ListRow.find)
                }
            }
            Section {
                ways(StartWay.first)
                ways(StartWay.more)
            }
            .labelStyle(.row)
        }
    }

    /// Mudlet's games the player has not added, with a search, which finds those hidden too
    private func finder(_ proxy: ScrollViewProxy) -> some View {
        List {
            notice
            if newcomer, !searching {
                Section {
                    StartWelcome {
                        ways(StartWay.first)
                    }
                    .id(ListRow.welcome)
                }
            }
            Section {
                if searching, found.isEmpty, hiddenFound.isEmpty {
                    Text(.startSearchNone(query.trimmingCharacters(in: .whitespaces)))
                }
                ForEach(found) { game in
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
            }
            if newcomer, !searching, !StartWay.more.isEmpty {
                Section {
                    ways(StartWay.more)
                }
                .labelStyle(.row)
            }
        }
        // In an iPad's column iOS hides the field until the list is pulled down, and nothing says so
        .searchable(
            text: $query, placement: isColumn ? .navigationBarDrawer(displayMode: .always) : .automatic,
            prompt: Text(.startSearch)
        )
        // A game's name is no word to correct
        .autocorrectionDisabled()
        .searchFocused($searchFocused)
        .onSubmit(of: .search) { focusFirstFound(proxy) }
        .onAppear { FocusProbe.start() }
        .onChange(of: searchFocused) { FocusProbe.say("searchFocused=\(searchFocused)") }
        .onChange(of: focusedRow) { FocusProbe.say("focusedRow=\(String(describing: focusedRow))") }
        // The list keeps its place, which would leave the better matches out of view above it
        .onChange(of: query) {
            guard searching, let first = found.first ?? hiddenFound.first else { return }
            proxy.scrollTo(ListRow.listed(first.name), anchor: .top)
        }
        // VoiceOver's two-finger scrub, and a hardware keyboard's Esc with the focus on a game: Android's Back
        .accessibilityAction(.escape) { leaveFinder() }
        .onKeyPress(.escape) { leaveFinder() ? .handled : .ignored }
    }

    /// Back to the player's own games, if they have some
    @discardableResult
    private func leaveFinder() -> Bool {
        guard finding, !newcomer else { return false }
        findingPicked = false
        return true
    }

    @ViewBuilder private var notice: some View {
        if let stayed {
            Section {
                Text(.profileDeletedGameStays(stayed.name))
            }
        }
    }

    private func ways(_ ways: [StartWay]) -> some View {
        ForEach(ways, id: \.self) { way in
            Group {
                switch way {
                case .add:
                    Button {
                        editing = EditorTarget(profile: nil)
                    } label: {
                        Label {
                            Text(.profileAdd)
                        } icon: {
                            Image(systemName: "plus")
                        }
                    }
                case .importProfile:
                    ProfileImportButton(picking: $importing)
                case .remote:
                    Button {
                        showingRemote = true
                    } label: {
                        Label {
                            Text(.remoteTitle)
                        } icon: {
                            Image(systemName: "desktopcomputer")
                        }
                    }
                case .selfTest:
                    selfTestButton
                }
            }
            .focused($focusedRow, equals: .way(way))
            .id(ListRow.way(way))
        }
    }

    @ViewBuilder private var selfTestButton: some View {
        #if DEBUG
            Button {
                // A game of the player's open under its name stays theirs: Connect would take it over
                if engine.game(SelfTest.profile) == nil {
                    showingSelfTest = true
                } else {
                    refusal = String(localized: .selfTestNameTaken)
                }
            } label: {
                Label {
                    Text(.selfTestTitle)
                } icon: {
                    Image(systemName: "stethoscope")
                }
            }
        #endif
    }

    // In parts, as the whole in one expression is more than the compiler checks in the time it gives itself
    private func screen(_ proxy: ScrollViewProxy) -> some View {
        presentingRemoteAndSelfTest(presenting(page(proxy)))
            .onChange(of: addresses, initial: true) {
                hidden.show(ListedGames.hiddenWithProfile(games, profiles: addresses, hidden: hidden.names))
            }
    }

    private func page(_ proxy: ScrollViewProxy) -> some View {
        ZStack {
            if finding { finder(proxy) } else { home }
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
        // Whichever way it came: a tap on Mudlet's, the editor, an import or a link
        .onChange(of: engine.profiles.map(\.name)) { known, now in
            if now.contains(where: { !known.contains($0) }) { findingPicked = nil }
        }
        // Under the large game, and the others open, it can be out of view: once laid out, as it may come from the
        // other page
        .onChange(of: openingRow) { _, row in
            guard let row else { return }
            Task { withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(row) } }
        }
        .onChange(of: finding) {
            query = ""
            justHidden = nil
        }
        .barTitle(finding ? Text(.startFind) : Text(.startMyGames), short: true, narrow: isColumn)
        .toolbar { bar }
        .safeAreaInset(edge: .bottom) {
            if let justHidden {
                HiddenGameUndo(name: justHidden) { undoHide(justHidden) }
            }
        }
        .onChange(of: hidden.names) {
            if let justHidden, !hidden.names.contains(justHidden) { self.justHidden = nil }
        }
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        if finding, !newcomer {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    leaveFinder()
                } label: {
                    Label {
                        Text(.startBack)
                    } icon: {
                        Image(systemName: "chevron.backward")
                    }
                }
                .help(Text(.startBack))
            }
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

    /// The app menu's: as the rows' buttons, whose shortcuts would work only while the list has them in view
    private var actions: StartScreenActions {
        StartScreenActions(
            addGame: { if !cover.covered { editing = EditorTarget(profile: nil) } },
            importProfile: transfers.importBusy ? nil : { if !cover.covered { importing = true } })
    }

    private func presenting(_ page: some View) -> some View {
        page.settingsScreen(
            isPresented: $showingSettings, settings: engine.settings,
            // Mudlet answers for no other's
            games: engine.games.filter { engine.isLoaded($0.name) }.map(\.settings)
        )
        .aboutScreen(isPresented: $showingAbout, engine: engine)
        // Not under what is presented over this screen, an editor say, which would drop it and leave its flag set
        .focusedSceneValue(\.openAbout, { if !cover.covered { showingAbout = true } })
        .focusedSceneValue(\.startScreen, inView ? actions : nil)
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
        .refusalAlert($refusal)
        .profileImporter(isPresented: $importing)
    }

    private func presentingRemoteAndSelfTest(_ page: some View) -> some View {
        page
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
    }

    /// The modifiers a player holds: an arrow key also carries `.numericPad`, as UIKit marks it
    private static let heldKeys: EventModifiers = [.command, .option, .control, .shift]

    /// Moves from the focused game; with the focus on another control (a game's ⓘ, Add a game), or none, the
    /// arrow is left to the system
    private func moveFocus(by step: Int, _ proxy: ScrollViewProxy) -> KeyPress.Result {
        let rows = keyRows
        guard let now = [pendingRow, focusedRow].compactMap({ $0 }).first(where: rows.contains),
            let at = rows.firstIndex(of: now), rows.indices.contains(at + step)
        else {
            return .ignored
        }
        moveFocus(to: rows[at + step], proxy)
        return .handled
    }

    /// Return in the search field: Tab goes into it and, in the simulator, types there, as in Apple's own Settings, so
    /// that no key would get to the games. For a hardware keyboard alone, and never with VoiceOver, whose focus the
    /// keyboard's could take along
    private func probe(_ proxy: ScrollViewProxy, _ mode: String) {
        guard let first = found.first else { return }
        let row = ListRow.listed(first.name)
        if mode == "resign" { searchFocused = false }
        proxy.scrollTo(row)
        Task {
            if mode == "late" { try? await Task.sleep(for: .seconds(1)) }
            for turn in 0..<30 {
                if mode == "kit" {
                    if turn % 10 == 5 { FocusProbe.ask() }
                } else if focusedRow != row {
                    focusedRow = row
                }
                try? await Task.sleep(for: .milliseconds(100))
                if turn % 5 == 0 {
                    FocusProbe.say("turn \(turn) row=\(String(describing: focusedRow)) \(FocusProbe.state)")
                }
            }
        }
    }

    private func focusFirstFound(_ proxy: ScrollViewProxy) {
        let hardware = PadConditions.shared.hardwareKeyboard
        FocusProbe.say(
            "submit, keyboard=\(hardware) voice=\(voiceOver) search=\(searchFocused) \(FocusProbe.state)")
        if !["none", "now", "keep", "keepEmpty"].contains(FocusProbe.mode), !FocusProbe.mode.hasPrefix("keepRow") {
            return probe(proxy, FocusProbe.mode)
        }
        guard PadConditions.shared.hardwareKeyboard, !voiceOver,
            let first = found.first ?? hiddenFound.first
        else { return }
        let row = ListRow.listed(first.name)
        moveFocus(to: row, proxy)
        // Once more where the list was scrolled far from it, and had not made the row yet, unless the player is on to
        // something else
        let asked = query
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            if focusedRow == nil, !searchFocused, finding, query == asked { moveFocus(to: row, proxy) }
        }
    }

    private func moveFocus(to next: ListRow, _ proxy: ScrollViewProxy) {
        // A list makes its rows as they scroll into view, and focus cannot go to a row not made yet
        // The welcome's buttons are in its row, which the list knows by that alone
        if finding, case .way(let way) = next, StartWay.first.contains(way) {
            proxy.scrollTo(ListRow.welcome)
        } else {
            proxy.scrollTo(next)
        }
        pendingRow = next
        Task {
            focusedRow = next
            // Landed or refused, the arrows go on from the focus the player sees
            if pendingRow == next { pendingRow = nil }
        }
    }

    private func largeGame(_ name: String, isOpen: Bool) -> some View {
        let game = isOpen ? engine.openGames.game(name) : nil
        let state = game.map(engine.connectionState(of:))
        let profile = engine.profile(named: name)
        return LargeGame(
            name: name, game: game, state: state,
            lastPlayed: engine.lastPlayed?.caseInsensitiveCompare(name) == .orderedSame,
            opening: engine.awaitsLoad(name), isFront: isFront(name),
            listed: ListedGames.game(
                of: ProfileAddress(name: name, host: profile?.host ?? "", port: profile?.port ?? 0), in: games),
            play: { isOpen ? bringToFront(name) : connect(name) },
            // While Mudlet retries too: its state stays once it has given up (`ConnectionState.takesConnect`). Not one
            // still online whose last connect or disconnect was refused, which reads as failed
            reconnect: state?.takesConnect == true && engine.game(name)?.online == false ? { connect(name) } : nil,
            edit: profile.map { profile in { editing = EditorTarget(profile: profile) } },
            close: { if let game { askToClose(game) } },
            focus: $gameFocus, keyFocus: $focusedRow
        )
        .modifier(profileActions(profile, isOpen: isOpen))
        .listRowBackground(isColumn ? RoundedRectangle(cornerRadius: 20).fill(Color(.tertiarySystemFill)) : nil)
    }

    /// The swipe's and the menu's Edit, and Delete, which an open game's profile waits with until it is closed
    private func profileActions(_ profile: Profile?, isOpen: Bool = false) -> ProfileActions {
        ProfileActions(
            edit: profile.map { profile in { editing = EditorTarget(profile: profile) } },
            delete: isOpen ? nil : profile.map { profile in { askToDelete(profile) } })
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
                .modifier(ProbeFocusable { add(game) })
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
        if !hiddenOffered.isEmpty, !searching {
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
        }
        ForEach(hiddenFound) { game in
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

    private func bringToFront(_ name: String) {
        // One closing opens again once it has closed, and one still loading is shown once it has
        guard engine.isOpen(name) else { return connect(name) }
        let other = !isFront(name)
        guard engine.setFront(name) else { return }
        // As Android's: bringing another game to the front from here is a switch the player knows of
        if other { FeatureCallouts.shared.dismiss(.gameSwitching) }
        used()
        open(name)
    }

    private func askToClose(_ game: OpenGame) {
        OpenGameRow.close(game.name, live: engine.connectionState(of: game).live, asking: $closing, now: closeNow)
    }

    private func openGameRow(_ game: OpenGame) -> some View {
        let profile = engine.profile(named: game.name)
        return OpenGameRow(
            game: game,
            state: engine.connectionState(of: game),
            isFront: isFront(game.name),
            bringToFront: { bringToFront(game.name) },
            close: { askToClose(game) },
            edit: profile.map { profile in { editing = EditorTarget(profile: profile) } },
            opening: engine.awaitsLoad(game.name),
            focus: $gameFocus,
            keyFocus: $focusedRow
        )
    }

    /// Closes the game, then gives VoiceOver's focus to the open game that takes its row's place, else to the large one
    private func closeNow(_ name: String) {
        let rows = mine.open
        guard attempt({ try close(name) }) else { return }
        gameFocus = OpenGameRow.focusAfterClosing(name, in: rows).map { .game($0) } ?? .large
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

/// The swipe's and the menu's actions on one of the player's games
private struct ProfileActions: ViewModifier {
    var edit: (() -> Void)?
    var delete: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .swipeActions {
                deleteButton
                editButton
            }
            .contextMenu {
                editButton
                deleteButton
            }
    }

    @ViewBuilder private var editButton: some View {
        if let edit {
            Button(action: edit) {
                Label {
                    Text(.profileEdit)
                } icon: {
                    Image(systemName: "pencil")
                }
            }
        }
    }

    @ViewBuilder private var deleteButton: some View {
        if let delete {
            Button(role: .destructive, action: delete) {
                Label {
                    Text(.profileDelete)
                } icon: {
                    Image(systemName: "trash")
                }
            }
        }
    }
}

/// A row of the start screen: a game open, one of the player's games, or one Mudlet lists.
enum ListRow: Hashable {
    /// The game shown large
    case large
    /// A game open, by its name
    case open(String)
    case profile(String)
    case listed(String)
    /// Show hidden games, or Show fewer games
    case hiddenToggle
    /// Find a game
    case find
    /// What a newcomer reads over Mudlet's games, to scroll to
    case welcome
    case way(StartWay)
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
        .modifier(ProbeStyle())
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
    /// Where a narrow logo stands in the width they all have
    var alignment: Alignment = .center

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
        .frame(width: height * 4, height: height, alignment: alignment)
        .padding(4)
        .background(.white, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
    }
}

/// A probe, never to be merged: ways of letting the keyboard's focus onto a row
private struct ProbeFocusable: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        switch FocusProbe.mode {
        case "keepRowFocusable":
            content.focusable().onKeyPress(.return) {
                FocusProbe.say("return on a row")
                action()
                return .handled
            }
        case "keepRowEdit":
            content.focusable(interactions: .edit).onKeyPress(.return) {
                FocusProbe.say("return on a row")
                action()
                return .handled
            }
        default: content
        }
    }
}

private struct ProbeStyle: ViewModifier {
    func body(content: Content) -> some View {
        if FocusProbe.mode == "keepRowAuto" { content } else { content.buttonStyle(.plain) }
    }
}
