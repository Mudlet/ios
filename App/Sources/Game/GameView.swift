import MudletCore
import SwiftUI

/// The game screen: the title with the connection's state, which switches games, the banner after a drop, the search
/// bar, the main console (`ConsoleView`), and the input line with its history. VoiceOver says new text as it comes.
struct GameView: View {
    let game: GameSession
    let profile: Profile?
    /// What this screen keeps while another game's shows in its place
    @Bindable var kept: GameScreenState
    /// Why the link last followed on this screen sent nothing; a test screen starts with one
    @State private var linkNotSent: ToastMessage?
    /// Where the player put the map
    @Bindable private var map: WindowMap

    @State private var atBottom = true
    // Counts the finds, so finding the same line again scrolls to it again
    @State private var searchSteps = 0
    @State private var searchFocusRequests = 0
    @State private var extrasShown = false
    @State private var aboutShown = false
    @State private var cover = CoverProbe()
    @State private var filesPicking = false
    @State private var selectingLines = false
    /// The connection state VoiceOver last heard of, so it hears a change of state and not each status
    @State private var heardConnection: ConnectionState?
    // ⌘↓ on the input line, which is outside the console's ScrollViewReader: each one scrolls to the newest
    @State private var jumpRequests = 0
    // The keys to the map in front, once what was over it has closed
    @State private var mapFocusRequests = 0
    // ⌘C there, while lines of the console are selected
    @State private var copyRequests = 0
    // ⌘C and ⌘A there while the lines' sheet is up, under which it can still have the focus (`SelectLinesSheet`)
    @State private var sheetCopies = 0
    @State private var sheetSelectAlls = 0
    // Not `selectingLines`, which stays set where SwiftUI drops the sheet for another presentation
    @State private var linesSheetUp = false
    @State private var padFitsOverText = true
    @State private var padOverText: PxRect?
    @State private var padUnderLine: CGFloat = 0
    @State private var refusal: String?
    @State private var unsentLinks = UnsentLinks()
    @State private var screen = UUID()
    @State private var cornerHidden = false
    /// What the scripts' windows, bars and borders draw over the console and round it, which the map in its corner
    /// keeps clear of
    @State private var windowsOverConsole: [CGRect] = []
    @State private var scriptMapperDrawn = false
    @State private var mapTakesEscape = false
    /// An iPad's bar has the window's own controls too, and in its narrowest window iOS leaves the title out for them,
    /// without a word of it
    private var titleMayBeLeftOut: Bool { UIDevice.current.userInterfaceIdiom == .pad && sizeClass == .compact }
    private var mapInFront: Bool { map.placement.place(fits: map.fits) == .inFront }
    /// Whether lines of the console are selected, and not under the map in front
    private var selectionShown: Bool { kept.place.selection != nil && !mapInFront }
    /// Whether this screen presents something over itself, which the tour waits for
    private var presenting: Bool {
        aboutShown || settingsShown || scriptsShown || extrasShown || selectingLines || filesPicking
            || game.secureOffered || game.refusedCertificate != nil
    }
    /// What may be over the game, each by itself, as one may wait under another. Select text gives the keys back itself
    private var overGame: [Bool] {
        [
            aboutShown, settingsShown, scriptsShown, packagesShown, extrasShown, filesPicking, refusal != nil,
            game.secureOffered, game.refusedCertificate != nil,
        ]
    }
    /// The same, with what the window has over it: the map in front has a hardware keyboard again after those too, as a
    /// menu they were opened from had taken it from the map before they came
    private var overScreen: [Bool] { overGame + [navigation.gamesShown, navigation.listOver] }
    @State private var settingsShown = false
    /// Whether the console's caret has the keyboard (the game's caret key)
    @State private var caret = false
    /// Whether the input line has the keyboard's focus
    @State private var lineHasFocus = false
    /// Whether the map was in front as the line lost the focus under a screen over the game, which gives it back as it
    /// closes; nil while none is owed
    @State private var lineOwedFocus: Bool?
    @State private var givingFocusBack: Task<Void, Never>?
    /// The field typed in, or the caret, as something came over the game, which has its hardware keyboard meanwhile
    @State private var coveredKeyboard = SwitcherKeyboard()
    @State private var lendingLate: Task<Void, Never>?
    /// Whether the map was in front as the input line was that field, or the caret had the keys; nil for another field
    @State private var coveredLine: Bool?
    /// Before a field, or the caret, gives its keys up to what comes over the game, as well as while that has them
    private var mapYieldsKeys: Bool {
        navigation.gamesShown || navigation.listOver || coveredKeyboard.owed
            || overGame.contains(true) && cover.keys != nil
    }
    /// The input line has the focus, or gets it back from the screen over the game
    private var lineTypedIn: Bool {
        lineHasFocus || coveredKeyboard.owed && coveredLine != nil || navigation.listHasKeys
    }
    /// What the input line is asked to do as the caret leaves, or as a switch comes to this game
    @State private var fromCaret: InputLine.Request?
    @State private var scriptsShown = false
    /// The pages the library opens with over it: none from the Scripts button, the trigger's maker from a line
    @State private var scriptsStart: [ScriptRoute] = []
    /// Whether the library's cover is up, which an ask swallowed by a presentation this screen cannot see leaves false
    @State private var scriptsUp = false
    @State private var packagesShown = false
    @State private var packagesUp = false
    /// Where the settings open: set by the certificate question's "Game settings", and shown once the question's
    /// sheet has gone
    @State private var settingsOpening: SettingsDestination?
    @AccessibilityFocusState private var bannerFocused: Bool
    /// A banner came that VoiceOver has not been taken to yet
    @State private var bannerUnread = false
    /// Whether Connect shows in the banner's place (`NotConnectedBar`)
    @State private var offersConnect = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(AppEngine.self) private var engine
    @Environment(\.gameNavigation) private var navigation
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.scenePhase) private var scenePhase
    /// Not while the tour shows, which keeps the keys from the screen
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.launchNotices) private var launchNotices
    /// Whether the notice of how the last run ended was up over this game, one the engine restored: its questions wait
    @State private var questionsHeld = false

    init(game: GameSession, profile: Profile?, kept: GameScreenState, linkNotSent: ToastMessage? = nil) {
        self.game = game
        self.profile = profile
        self.kept = kept
        map = kept.map
        _linkNotSent = State(initialValue: linkNotSent)
    }

    var body: some View {
        everything
            // The scripts close as by their Done, which keeps what was changed on an item's page and not applied. What
            // the game asks stays: it is for the player to answer
            .environment(\.inAGame, true)
            .putAwayForAGame {
                filesPicking = false
                scriptsShown = false
                packagesShown = false
                extrasShown = false
                selectingLines = false
                settingsShown = false
                aboutShown = false
            }
            .onChange(of: overScreen) { before, now in
                // One of them closes
                if zip(before, now).contains(where: { $0 && !$1 }) {
                    givingFocusBack?.cancel()
                    givingFocusBack = Task { await giveFocusBack() }
                } else if navigation.gamesShown || navigation.listOver {
                    givingFocusBack?.cancel()
                }
            }
    }

    /// The height a banner that scrolls leaves the text, more where the bar for the selected lines is over that
    private var leftByBanner: CGFloat { selectionShown ? 110 : 36 }

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Whether the game's address and Connect are in the banner's place
    private var offersToConnect: Bool { notConnected && (offersConnect || engine.connectWaits(game.name)) }

    /// A phone on its side with the keyboard up, which leaves some 90 points: two rows, the input line's one of them
    private var twoRows: Bool { verticalSizeClass == .compact && PadConditions.shared.keyboardUp }

    /// The search has the banner's row there: the title says what the connection is, and its menu reconnects
    private var searchTakesRow: Bool { twoRows && kept.searching }
    private var bannerShown: Bool { game.banner != nil && !searchTakesRow }

    /// The largest text of the bars for a search and for the selected lines: with a banner over them, the input line and
    /// the keyboard, they are more than a small phone holds at the largest
    private var besideABanner: DynamicTypeSize {
        let phone = sizeClass == .compact || verticalSizeClass == .compact
        return phone && (game.banner != nil || offersToConnect) ? .accessibility2 : .accessibility5
    }

    /// What the text would gain with the pad gone from under the line. Not all of it with a banner, which takes some back
    /// where it had to scroll: the pad would not fit over the text after all, and go back and forth
    private var spareForPad: CGFloat {
        game.banner == nil ? padUnderLine : max(padUnderLine - leftByBanner, 0)
    }

    /// Apart from the rest of the body, as the two in one are more than the compiler takes
    private var everything: some View {
        BoundKeys(
            game: game, caret: caret, caretReachable: !mapInFront,
            onCaretKey: { if caret { leaveCaret("") } else { caret = true } },
            onCaretTyped: { leaveCaret("") }
        ) {
            VStack(spacing: 0) {
                if let banner = game.banner, bannerShown {
                    ConnectionBannerView(
                        name: game.name, banner: banner, focused: $bannerFocused, leaves: leftByBanner, low: twoRows,
                        reconnect: { game.reconnect(to: profile) }, stop: { game.disconnect() }
                    )
                    // The game's text gives its room to the banner, not half of it alone, as the input line's below
                    .layoutPriority(1)
                } else if offersToConnect, !searchTakesRow {
                    NotConnectedBar(
                        name: game.name, profile: profile, waits: engine.connectWaits(game.name),
                        refusals: engine.connectRefusals(game.name), low: twoRows, connect: connect
                    )
                    .layoutPriority(1)
                }
                if kept.searching {
                    ConsoleSearchBar(
                        lines: SearchedLines(game.lines, linesAdded: game.linesAdded), search: $kept.search,
                        onFound: { found in
                            kept.searchFound = found
                            searchSteps += 1
                        }, onClose: closeSearch, focusRequests: searchFocusRequests, takesEscape: !selectionShown,
                        oneRow: twoRows
                    )
                    .dynamicTypeSize(...(twoRows ? DynamicTypeSize.accessibility1 : .accessibility5))
                    .dynamicTypeSize(...besideABanner)
                    // As tall as it is, as the input line
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                }
                GameMapLayers(
                    model: game.mapModel, foreground: colors.foreground.rgb, background: colors.background.rgb,
                    behindText: game.settings.value(AppSetting.mapBehindText),
                    inCorner: game.settings.value(AppSetting.mapInCorner),
                    besideText: game.settings.value(AppSetting.mapBesideText),
                    scriptMapper: MapPlacement.scriptMapperShown(game.scriptWindows.state.windows),
                    scriptMapperDrawn: scriptMapperDrawn,
                    placement: $map.placement, window: map.id, windows: windowsOverConsole,
                    focusRequests: mapFocusRequests, typing: lineTypedIn,
                    // A binding on it comes first, as on the history's, and in the scripts over this it is the Lua
                    // field's own Find and Replace, which a key command of what is under them could take
                    besideSearchKey: scriptsUp
                        || game.keyBindings.contains { $0 == GameShortcuts.binding(.findRoom) }
                        ? nil : .game(.findRoom),
                    hideCorner: {
                        engine.settings.set(AppSetting.mapInCorner, false)
                        cornerHidden = true
                    },
                    toInputLine: { fromCaret = .focus }
                ) {
                    ScriptWindowsArea(session: game.scriptWindows) {
                        console.modifier(ConsoleFileDrop(game: game, picking: $filesPicking))
                            .tourTarget(.console)
                    } overConsole: {
                        // Over the console alone, as on Android: the scripts' bars, borders and windows' switcher
                        // round it stay in reach
                        ZStack(alignment: .top) {
                            // The map in front hides the text and what is over it, so the pad goes under the input
                            // line, as on Android
                            if !mapInFront {
                                MovementPadOverText(
                                    game: game, spare: spareForPad, fits: $padFitsOverText, placed: $padOverText)
                            }
                            // The map in front and the map beside show the download in their own bar. At the top,
                            // where Android's is at the bottom: the pad over the text and the jump to the newest line
                            // are there
                            VStack(spacing: 0) {
                                // As Android's toolbar floats: room made for it would tell the game and its scripts of
                                // another size as each selection comes and goes
                                if selectionShown {
                                    LineSelectionBar(
                                        game: game, place: kept.place, copyRequests: copyRequests, takesEscape: !caret,
                                        makeTrigger: makeTrigger
                                    )
                                    .dynamicTypeSize(...besideABanner)
                                }
                                if map.placement.place(fits: map.fits) == .none {
                                    MapAutoDownloadNotice(auto: game.mapAutoDownload, model: game.mapModel)
                                    MapCornerHiddenNotice(shown: $cornerHidden) {
                                        engine.settings.set(AppSetting.mapInCorner, true)
                                    }
                                }
                            }
                        }
                    }
                    .environment(\.escapeTaken, kept.searching || selectionShown || mapInFront)
                    .environment(\.appMapInFront, mapInFront)
                }
                // For the app's own map, which is not under itself in front
                .environment(\.escapeTaken, kept.searching || selectionShown)
                .environment(\.mapYieldsKeys, mapYieldsKeys)
                // The action is not isolated to the main actor in the SDK, though SwiftUI calls it there
                .onPreferenceChange(MapFitsBeside.self) { fits in MainActor.assumeIsolated { map.fits = fits } }
                .onPreferenceChange(WindowsOverConsole.self) { rects in
                    MainActor.assumeIsolated { windowsOverConsole = rects }
                }
                .onPreferenceChange(ScriptMapperDrawn.self) { drawn in
                    MainActor.assumeIsolated { scriptMapperDrawn = drawn }
                }
                // At the bottom are the pad over the text and the jump to the newest line
                .toastNotice($linkNotSent, at: .top)
                .lostFontNotice(in: $linkNotSent)
                .environment(\.unsentLinks, unsentLinks)
                .onChange(of: unsentLinks.count) { linkNotSent = ToastMessage(game.whyLinkSentNothing()) }
                .onPreferenceChange(MapTakesEscape.self) { takes in
                    MainActor.assumeIsolated { mapTakesEscape = takes }
                }
                Divider()
                    .layoutPriority(1)
                GameInputArea(
                    game: game, typed: kept.typed, onJumpToNewest: atBottom ? nil : { jumpRequests += 1 },
                    onCopyConsole: linesSheetUp
                        ? { sheetCopies += 1 } : selectionShown ? { copyRequests += 1 } : nil,
                    // The input line's again as the sheet slides away; a second ⌘C then would copy its text over the lines
                    onSelectAllLines: selectingLines && linesSheetUp ? { sheetSelectAlls += 1 } : nil,
                    padFitsOverText: padFitsOverText && !mapInFront,
                    padHeight: $padUnderLine, fromCaret: $fromCaret,
                    // Alone it has the room for larger text, but at the accessibility sizes would leave the game's not a line
                    oneRow: twoRows
                        && (game.banner != nil || offersToConnect || kept.searching || typeSize.isAccessibilitySize),
                    // A caret still waiting for the focus would take it back
                    onFocused: { focused in
                        lineHasFocus = focused
                        if focused {
                            caret = false
                            lineOwedFocus = nil
                        }
                    },
                    escapeTaken: {
                        cover.covered || selectionShown || kept.searching || mapInFront || mapTakesEscape
                    },
                    passesFocusOn: {
                        // Under what covers the whole screen this is in no window. Select text, which a question may wait
                        // under, gives nothing owed back
                        guard overGame.contains(true), !linesSheetUp, cover.covered || !cover.inWindow else {
                            return true
                        }
                        lineOwedFocus = mapInFront
                        return false
                    }
                )
                .tourTarget(.inputLine)
                .layoutPriority(1)
            }
        }
        .tourScreen(ready: !presenting)
        // The map in front covers the text, which no keyboard focus then reaches
        .onChange(of: mapInFront) { _, inFront in
            if inFront { caret = false }
        }
        // Under the title, as Android's, until the player switches or taps the title, never over what this screen
        // presents. Not on the title: a toolbar item's overlay is cut to the navigation bar
        .featureCallout(
            .gameSwitching, wanted: engine.openGames.names.count > 1 && !presenting, place: .underTop
        )
        // For a script's mapper window, wherever the script windows are drawn
        .environment(\.scriptMapper, game.mapperModel)
        .navigationTitle(Text(verbatim: game.name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                GameSwitcherTitle(
                    games: engine.openGames, loading: engine.loadingGames, stateOf: engine.connectionState(of:),
                    arrivingFromRight: navigation.arrival?.name == game.name ? navigation.arrival?.fromRight : nil,
                    showGames: navigation.showGames, scriptsStopped: game.scriptsStopped,
                    reconnect: { game.reconnect(to: profile) },
                    disconnect: game.connectionState.canDisconnect ? { game.disconnect() } : nil,
                    switchTo: { name, fromRight in
                        switched(navigation.show(name, fromRight))
                    },
                    onArrived: navigation.arrived
                )
            }
            // Before the scripts' and the map's buttons, as Android's Extensions button is
            if CommandsMenu.shown(game.scriptWindows) {
                ToolbarItem(placement: .primaryAction) {
                    CommandsMenu(session: game.scriptWindows)
                }
            }
            // Before the map's button, as Android's title bar has it
            ToolbarItem(placement: .primaryAction) {
                Button {
                    openScripts()
                } label: {
                    Label {
                        Text(.scriptsOpen(game.name))
                    } icon: {
                        Image(systemName: "wand.and.stars")
                    }
                }
                .tourTarget(.scripts)
            }
            ToolbarItem(placement: .primaryAction) {
                MapToggleButton(placement: $map.placement, fits: map.fits)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Section {
                        // The title bar's map button too, where a hardware keyboard's menu or VoiceOver reaches it here
                        Button {
                            map.placement = map.placement.toggled(fits: map.fits)
                        } label: {
                            Label {
                                Text(.appMapShow)
                            } icon: {
                                Image(systemName: "map")
                            }
                        }
                        .accessibilityIdentifier(AccessibilityIDs.gameMenuMap)
                        Button(action: openSearch) {
                            Label {
                                Text(.searchOpen)
                            } icon: {
                                Image(systemName: "magnifyingglass")
                            }
                        }
                        Button {
                            selectingLines = true
                        } label: {
                            Label {
                                Text(.selectLinesOpen)
                            } icon: {
                                Image(systemName: "selection.pin.in.out")
                            }
                        }
                        Button {
                            filesPicking = true
                        } label: {
                            Label {
                                Text(.gameDropFiles)
                            } icon: {
                                Image(systemName: "doc.badge.plus")
                            }
                        }
                        Button {
                            extrasShown = true
                        } label: {
                            Label {
                                Text(.gameExtrasOpen)
                            } icon: {
                                Image(systemName: "slider.horizontal.3")
                            }
                        }
                        Button {
                            game.reconnect(to: profile)
                        } label: {
                            Label {
                                // Which game, as Android's menu says: another may be connected behind it
                                Text(.gameReconnectTo(game.name))
                            } icon: {
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                        Button(role: .destructive) {
                            game.disconnect()
                        } label: {
                            Label {
                                // As Android's game menu: what it stops while a connect is under way
                                if case .connecting = game.connectionState {
                                    Text(.gameStopTo(game.name))
                                } else {
                                    Text(.gameDisconnectFrom(game.name))
                                }
                            } icon: {
                                Image(systemName: "xmark.circle")
                            }
                        }
                        // Mudlet's retries are stopped by it too, between their attempts
                        .disabled(!game.connectionState.canDisconnect)
                    } header: {
                        if titleMayBeLeftOut { Text(verbatim: game.name) }
                    }
                    Section {
                        Button(action: navigation.showGames) {
                            Label {
                                Text(.gamesMenu)
                            } icon: {
                                Image(systemName: "square.stack")
                            }
                        }
                    }
                    Section {
                        Button {
                            packagesShown = true
                        } label: {
                            Label {
                                Text(.packagesOpen(game.name))
                            } icon: {
                                Image(systemName: "shippingbox")
                            }
                        }
                        Button {
                            settingsShown = true
                        } label: {
                            Label {
                                Text(.settingsTitle)
                            } icon: {
                                Image(systemName: "gear")
                            }
                        }
                        .accessibilityIdentifier(AccessibilityIDs.gameMenuSettings)
                        Button {
                            aboutShown = true
                        } label: {
                            Label {
                                Text(.aboutTitle)
                            } icon: {
                                Image(systemName: "questionmark.circle")
                            }
                        }
                        .accessibilityIdentifier(AccessibilityIDs.gameMenuAbout)
                    }
                } label: {
                    Label {
                        Text(.gameMenu)
                    } icon: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                // Where the settings are, as Android's menu
                .tourTarget(.settings)
            }
        }
        .onAppear {
            game.readSettings()
            announceWhileVoiceOverRuns()
            heardConnection = game.connectionState
            if let text = game.appeared(state: game.statuses["connection"] == nil ? nil : game.connectionState) {
                // Over what VoiceOver says of the input line taking the keyboard, or of the map in front as it comes;
                // after a close, not over what says so
                GameSession.post(text, assertive: kept.takesKeyboard)
            }
        }
        // Once the switcher has let go of the focus, and this game's map has been measured
        .task(id: navigation.gamesShown) {
            guard kept.takesKeyboard, !navigation.gamesShown else { return }
            kept.takesKeyboard = false
            // The on-screen keyboard would cover the text the player came to read, or the map in front
            if !mapInFront && PadConditions.shared.hardwareKeyboard { await giveLineFocus() }
        }
        .task(id: openedNow) { await giveOpenedKeyboard() }
        // The game's own status rather than `OpenGames`', which would draw the screen again for every line of every game
        .onChange(of: game.connectionState) { _, now in
            if let text = GameSwitcherText.connectionAnnouncement(
                name: game.name, was: heardConnection, now: now, bannerShown: bannerShown)
            {
                GameSession.post(text, assertive: false)
            }
            heardConnection = now
        }
        .onChange(of: voiceOver) { announceWhileVoiceOverRuns() }
        .onChange(of: scenePhase) { announceWhileVoiceOverRuns() }
        // VoiceOver goes to the banner's words, so a player listening to the game hears the connection end, and
        // Reconnect is the next swipe: an announcement alone would be cut off by the game's text that follows. A turn
        // after the banner changes, as focus set in the update that adds an element can find it not there yet
        .onChange(of: game.banner) { _, banner in
            bannerUnread = banner != nil
            if banner == nil { bannerFocused = false }
        }
        // Once it shows, where the search has its row at first, and not again as it goes and comes with the keyboard
        .onChange(of: [bannerShown, bannerUnread]) { was, _ in
            guard bannerShown, bannerUnread else { return }
            let waited = was[1]
            Task {
                // The keyboard may be gone for a moment alone, and the search still in use
                if waited { try? await Task.sleep(for: .milliseconds(500)) }
                guard bannerShown else { return }
                bannerFocused = true
                bannerUnread = false
            }
        }
        // As the screen shows too, for a clear while another game's showed
        .onChange(of: game.clears, initial: true) { _, clears in
            defer { kept.clearsSeen = clears }
            guard let seen = kept.clearsSeen, seen != clears else { return }
            kept.search.queryChanged(kept.search.query)
            kept.searchFound = nil
            // Else a selection of the line being written would go on to the next line, which takes its number
            kept.place.selection = nil
        }
        // None while the library or the package manager is up: the menu's keys would act on the game behind it, and a
        // presentation asked for then is not shown, its flag left set
        .focusedSceneValue(
            \.gameScreen,
            scriptsUp || packagesUp
                ? nil
                : GameScreenActions(
                    game: game, profile: profile,
                    search: openSearch,
                    games: engine.openGames.names, loading: engine.loadingGames, showGames: navigation.showGames,
                    switchTo: { switchTo($0) },
                    openScripts: { openScripts() }, openSettings: { settingsShown = true },
                    covered: { cover.covered },
                    caretKey: mapInFront ? .none : game.settings.value(AppSetting.caretKey))
        )
        .coverProbe(cover)
        .opensScriptWebPages(engine.webPages)
        // The whole screen, as Android's: the Lua field wants the room, and the library has a Done of its own
        .fullScreenCover(isPresented: $scriptsShown) {
            ScriptLibraryView(
                library: game.scripts, variables: game.variables, errors: game.errors, start: scriptsStart
            )
            .environment(\.scriptsGame, game)
            .onAppear { scriptsUp = true }
            .onDisappear { scriptsUp = false }
            .tellsWhetherUp(listOverGame)
        }
        .sheet(isPresented: $extrasShown) { GameExtrasSheet(game: game, profile: profile).tellsWhetherUp(listOverGame) }
        .aboutScreen(isPresented: $aboutShown, engine: engine, up: listOverGame)
        // Not nil while the library or the package manager is up, which would leave the key to the start screen's,
        // whose About cannot show over it: blocked instead, so the menu's item is disabled. Not under anything else
        // presented over this screen either, the history say, which would drop it and leave its flag set.
        .focusedSceneValue(\.openAbout, { if !cover.covered { aboutShown = true } })
        .focusedSceneValue(\.aboutBlocked, scriptsUp || packagesUp)
        .modifier(
            SelectLinesPresenter(
                shown: $selectingLines, up: $linesSheetUp, game: game, cover: cover, copyRequests: sheetCopies,
                selectAllRequests: sheetSelectAlls, makeTrigger: makeTrigger, scriptsUp: scriptsUp,
                toGame: giveKeysBack)
        )
        // The whole screen, as Android's package manager is a screen of its own
        .fullScreenCover(isPresented: $packagesShown) {
            PackagesView(
                game: game.name, manager: game.packages, repository: game.repository,
                downloads: GameSession.packageDownloads, windows: game.scriptWindows
            )
            .onAppear { packagesUp = true }
            .onDisappear { packagesUp = false }
            .tellsWhetherUp(listOverGame)
        }
        .onDisappear { game.setAnnouncer(nil, screen: screen) }
        .heldByLaunchNotice($questionsHeld)
        .task(id: [notConnected, mayConnectItself]) {
            guard notConnected else {
                offersConnect = false
                return
            }
            guard !offersConnect, !mayConnectItself else { return }
            // A moment, in which a connect just asked for, or the engine's own as the game has loaded, begins
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            offersConnect = true
        }
        .alert(
            Text(.secureOfferTitle),
            // The alert's own closing changes nothing: each button says what it does, "Not now" (Escape too)
            // putting it away
            isPresented: Binding(get: { game.secureOffered && !questionsWait }, set: { _ in })
        ) {
            Button {
                answerSecureOffer(true)
            } label: {
                Text(.secureOfferAccept)
            }
            Button {
                answerSecureOffer(false)
            } label: {
                Text(.secureOfferDecline)
            }
            Button(role: .cancel) {
                // Answers neither: the game asks again with its next offer
                game.postponeSecureOffer()
            } label: {
                Text(.secureOfferLater)
            }
        } message: {
            Text(.secureOfferText)
        }
        .sheet(
            item: Binding(
                get: { questionsWait ? nil : game.refusedCertificate.map(IdentifiedCertificate.init) }, set: { _ in }),
            // The settings wait for the question to go: a full-screen cover presented while a sheet leaves is not
            // shown
            onDismiss: { settingsShown = settingsOpening != nil }
        ) { item in
            CertificateQuestion(
                certificate: item.certificate,
                accept: {
                    do {
                        try game.acceptCertificate(item.certificate, reconnectingTo: profile)
                        return nil
                    } catch {
                        return String(describing: error)
                    }
                },
                openSettings: { row in
                    // Not when a later refusal took its place: that question stays, and its own going opens nothing
                    if game.dismissCertificate(item.certificate) {
                        settingsOpening = SettingsDestination(game: game.name, row: row)
                    }
                },
                cancel: { game.dismissCertificate(item.certificate) }
            )
            .tellsWhetherUp(listOverGame)
        }
        .settingsScreen(
            isPresented: $settingsShown, settings: engine.settings, games: [game.settings], newGames: false,
            opening: settingsOpening, up: listOverGame
        )
        .onChange(of: settingsShown) { if !settingsShown { settingsOpening = nil } }
        .refusalAlert($refusal)
    }

    /// Asked for while something this screen cannot see is presented over it (the history sheet, a pad or map
    /// dialog), the cover is not shown and its flag stays set: set again on a later turn, so the next ask, the button's
    /// or the key's, shows it
    private func openScripts(_ start: [ScriptRoute] = []) {
        scriptsStart = start
        guard scriptsShown else {
            scriptsShown = true
            return
        }
        scriptsShown = false
        Task { scriptsShown = true }
    }

    private func makeTrigger(from line: String) {
        openScripts([.triggerFromLine(line, recent: game.lines.map(\.text))])
    }

    /// Brings an open game to the front from the keyboard, its title coming in from the side the swipe would bring it
    private func switchTo(_ name: String) {
        let games = engine.openGames.names
        guard name != game.name, let at = games.firstIndex(of: name), let from = games.firstIndex(of: game.name) else {
            return
        }
        _ = switched(
            navigation.show(
                name, GameSides.arrivesFromRight(forward: at > from, rightToLeft: layoutDirection == .rightToLeft)))
    }

    /// A switch the player made shows they know of it, so the callout about it goes for good
    private func switched(_ shown: Bool) -> Bool {
        if shown { FeatureCallouts.shared.dismiss(.gameSwitching) }
        return shown
    }

    private func openSearch() {
        // Before the search's field asks for the focus, which a caret still waiting for it would take back
        caret = false
        // Nor is the line to have the keys the menu this was picked in took from the caret
        if coveredKeyboard.owesCaret { coveredKeyboard.forget() }
        // Emptied here rather than as it closes, when its field can still write its text once more as editing ends
        if !kept.searching { kept.search.queryChanged("") }
        kept.searching = true
        searchFocusRequests += 1
    }

    private func closeSearch(hadFocus: Bool) {
        kept.searching = false
        kept.searchFound = nil
        // The focus goes on to where keys type, as desktop's find bar gives it to its console. On a touch screen it would
        // bring the on-screen keyboard back over the text.
        if hadFocus && PadConditions.shared.hardwareKeyboard { fromCaret = .focus }
    }

    private var console: some View {
        ConsoleView(
            game: game, place: kept.place, atBottom: $atBottom, jumpRequests: jumpRequests,
            searchFound: kept.searchFound,
            searchSteps: searchSteps, searchQuery: kept.searching ? kept.search.query : "", padOverText: padOverText,
            lineActions: ConsoleLineActions(
                search: openSearch, makeTrigger: makeTrigger, copySelection: { copyRequests += 1 }),
            caret: caret, onCaretLeft: leaveCaret, onCaretCovered: lendCaret)
    }

    private var questionsWait: Bool { questionsHeld || launchNotices?.busy == true }

    /// The console's own colours, where a run sets none; the screen around it keeps the system's, as on Android
    private var colors: ConsoleColors {
        ConsoleColors.of(game.statuses["consoleColors"])
    }

    /// The caret gives the keyboard back: to the input line, with what was typed if anything, or, for nil, nowhere:
    /// whatever has the focus keeps it (a tapped field, or the input line when there was no line to read)
    private func leaveCaret(_ typed: String?) {
        caret = false
        guard let typed else { return }
        fromCaret = typed.isEmpty ? .focus : .typed(typed)
    }

    /// The player disconnected it or opened it offline, or it was not connected before the engine restored it
    private var notConnected: Bool { engine.isLoaded(game.name) && game.connectionState == .disconnected }

    /// Told of no connection yet, the engine may be about to connect it, once it has loaded the others it restores
    private var mayConnectItself: Bool { game.statuses["connection"] == nil && engine.loadsAny }

    /// As a tap on the game in the start screen, which connects one opened offline too; false where it was refused
    private func connect() -> Bool {
        do {
            try engine.connectAgain(game.name, from: navigation.window)
            return true
        } catch {
            refusal = String(describing: error)
            return false
        }
    }

    /// As Select text closes. Without a hardware keyboard it would bring the on-screen one up over the text, and with
    /// VoiceOver on cut off what it says of the lines copied.
    private func giveKeysBack() {
        guard PadConditions.shared.hardwareKeyboard, !voiceOver else { return }
        if mapInFront {
            mapFocusRequests += 1
        } else {
            Task { await giveLineFocus() }
        }
    }

    /// As a screen with a list has come up over the game, or gone. A field typed in under it would keep a hardware
    /// keyboard's arrows from that list. Not as the screen is asked for: one dropped, or one that waits, would take the
    /// keys all the same.
    private func listOverGame(_ up: Bool) {
        lendingLate?.cancel()
        guard up else {
            // Turned on meanwhile, its focus stays where it is
            guard !UIAccessibility.isVoiceOverRunning else {
                coveredKeyboard.forget()
                return
            }
            giveCoveredBack()
            return
        }
        coveredKeyboard.hold()
        lendCovered()
        // One given the focus as this came up has it a moment later, as the line of a game just opened, and the
        // password's in the line's place whenever the game asks
        lendingLate = Task {
            weak var before: UIView?
            while cover.exists {
                guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
                // A field new since the last look may be the line, of whose focus SwiftUI tells a moment later
                let typing = cover.typing
                if lineHasFocus || typing === before { lendCovered() }
                before = typing
            }
        }
    }

    private func giveCoveredBack() {
        coveredKeyboard.giveBack(over: cover, listShown: true, always: true, closing: { false }) {
            // As a game just opened has it: after the tour too, which Help and about may have asked for, and in whatever
            // the game has in the line's place by then
            guard !coveredKeyboard.owesCaret else { return kept.openedByPlayer(from: nil, toPassword: true) }
            // Another took the line's place meanwhile, as the game asked for a password or stopped asking
            guard let besideMap = coveredLine, !UIAccessibility.isVoiceOverRunning else { return }
            lineOwedFocus = besideMap
            givingFocusBack?.cancel()
            givingFocusBack = Task { await giveFocusBack() }
        }
    }

    /// What took the caret's keys may tell no one that it closes, as the commands' history: the line has them after it,
    /// for a command picked there too. With VoiceOver on its place on the screen stays where it is.
    private func lendCaret() {
        guard caret else { return }
        caret = false
        guard !UIAccessibility.isVoiceOverRunning, !coveredKeyboard.owed else { return }
        coveredLine = mapInFront
        coveredKeyboard.lendCaret()
        giveCoveredBack()
    }

    private func lendCovered() {
        // The game's own field, not one the screen over it has taken the focus to
        guard let keys = cover.keys, !UIAccessibility.isVoiceOverRunning,
            PadConditions.shared.hardwareKeyboard || coveredKeyboard.owed
        else { return }
        // The caret's go to the line
        if lineHasFocus || keys is KeysTaker.TakerView {
            coveredLine = mapInFront
        } else if !coveredKeyboard.owes(keys),
            !coveredKeyboard.owed || (keys as? UITextField)?.isSecureTextEntry != true
        {
            // Not for the line's own field again, nor the password's in its place: SwiftUI tells of their focus a moment
            // later
            coveredLine = nil
        }
        coveredKeyboard.lend(from: cover, listShown: true)
    }

    /// Once nothing is over this screen. iPadOS then gives the focus back to a field or a list's row that had it, but not
    /// to the input line where another field took its place meanwhile, nor to the map, which takes it only where nothing
    /// has a moment later.
    private func giveFocusBack() async {
        // The open games' list or an iPad's list is up: it asks again as it closes, and what is owed is owed until then
        guard !navigation.gamesShown, !navigation.listOver else { return }
        // A keyboard connected meanwhile, or the map come to the front, has the map take the focus itself (`MapCanvas`)
        guard lineOwedFocus != nil || mapInFront && PadConditions.shared.hardwareKeyboard && !voiceOver else { return }
        var clear = 0
        // What closes is gone well within that. What comes up in its place, a question say, asks again as it closes
        for _ in 0..<50 where clear < 4 {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            // Under what covers the whole screen this is in no window
            clear = cover.covered || !cover.inWindow ? 0 : clear + 1
        }
        if clear == 4 {
            if let besideMap = lineOwedFocus, besideMap || !mapInFront {
                if cover.typingInWindow == nil { await giveLineFocus(besideMap: besideMap) }
            } else if mapInFront, PadConditions.shared.hardwareKeyboard, !voiceOver, !cover.hasFocus {
                mapFocusRequests += 1
            }
        }
        // Still owed where something else is up that asks again as it closes, but not for what no one tells the end of:
        // the keyboard would come up as some later screen closes
        if !Task.isCancelled, !overGame.contains(true) { lineOwedFocus = nil }
    }

    private var openedNow: Opened {
        Opened(
            times: kept.opened, enabled: isEnabled, hidesInput: game.hidesInput, listOver: navigation.listOver,
            gamesShown: navigation.gamesShown)
    }

    private struct Opened: Equatable {
        let times: Int
        let enabled: Bool
        let hidesInput: Bool
        let listOver: Bool
        // From before they are up: asked for just then, the focus would come to the line under them
        let gamesShown: Bool
    }

    /// Gives the input line a hardware keyboard once the player has opened the game, as desktop's command line has it:
    /// once the tour, an alert, a sheet, the open games or an iPad's list over the screen, or the game's question for a
    /// password has gone. Not without one, whose place the on-screen keyboard would take, over the text; nor with
    /// VoiceOver, whose place on the screen the focus would move; nor once the player has gone elsewhere: to the caret,
    /// a search or another field
    private func giveOpenedKeyboard() async {
        guard kept.openedOwed, isEnabled, !game.hidesInput || kept.openedToPassword, !navigation.listOver,
            !navigation.gamesShown
        else { return }
        let searches = searchFocusRequests
        var held = 0
        var asked = 0
        var elsewhere = 0
        var tourLooks = 0
        while held < 2, asked < 20, elsewhere < 3 {
            // Not before the tour, which would take it again, but it may wait for something else
            if !cover.covered, cover.inWindow, GameTourShown(defaults: .standard).due, tourLooks < 50 {
                tourLooks += 1
            } else if !cover.covered, cover.inWindow {
                // VoiceOver as it is by now, not as it was when this began to wait
                guard PadConditions.shared.typedWithKeyboard, !UIAccessibility.isVoiceOverRunning, !caret, !mapInFront,
                    searchFocusRequests == searches
                else { break }
                if lineHasFocus {
                    held += 1
                } else if let typing = cover.typing, typing !== kept.openedFrom || !(typing is UISearchTextField) {
                    // Or the line itself, of whose focus SwiftUI tells a moment later, or the last game's, about to go.
                    // The list's search gives the focus up to the line
                    elsewhere += 1
                } else {
                    held = 0
                    asked += 1
                    fromCaret = .focus
                }
            }
            // The tour came, or the game asks for a password: the line has it after that
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
        }
        kept.openedDone()
    }

    /// Asks for the input line's focus until it stays: a request made while the last game's line, or the switcher, is
    /// still giving the focus up is dropped. Not under the switcher as it leaves, or whatever else covers the screen,
    /// and no more once the player has gone elsewhere: to the caret, the search or the map in front, unless the line had it
    /// `besideMap`.
    private func giveLineFocus(besideMap: Bool = false) async {
        var looksHeld = 0
        let searches = searchFocusRequests
        for _ in 0..<20
        where looksHeld < 2 && !caret && (besideMap || !mapInFront) && searchFocusRequests == searches {
            if lineHasFocus {
                looksHeld += 1
            } else if !cover.covered, cover.inWindow {
                looksHeld = 0
                fromCaret = .focus
            }
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
        }
    }

    private func answerSecureOffer(_ accept: Bool) {
        do {
            try game.answerSecureOffer(accept)
        } catch {
            refusal = String(describing: error)
        }
    }

    // In the background or behind the lock screen VoiceOver says no announcement, so the engine's text to speech says
    // scripts' speech then; over Control Center or a call's banner (inactive) VoiceOver still says them.
    private func announceWhileVoiceOverRuns() {
        game.setAnnouncer(
            voiceOver && scenePhase != .background
                // Not queued: in a flood the newest is said over the last, so what is heard keeps up with the game, as
                // Android's polite live region replaces what it has not read
                ? { text in AccessibilityNotification.Announcement(text).post() }
                : nil,
            screen: screen)
    }
}

/// In the banner's place while the game is not connected and nothing is wrong, after the player's Disconnect or an Open
/// offline: its address, and Connect, which Android has in its title bar, whose room a phone's needs for the title here
struct NotConnectedBar: View {
    let name: String
    let profile: Profile?
    /// Connect was asked for, and waits for another game to load
    let waits: Bool
    /// How many of the game's connects have been refused after they were asked for
    let refusals: Int
    /// As the banner's
    let low: Bool
    /// False where that was refused, which the player is told
    let connect: () -> Bool
    /// Just tapped, or its wait just over: the engine tells that it connects a moment later, in which a second tap would
    /// dial twice
    @State private var tapped = false

    var body: some View {
        Group {
            if low {
                HStack {
                    // Cut in its middle where it is too long, as its port tells games apart too
                    address
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .truncationMode(.middle)
                    Spacer()
                    button.fixedSize()
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        address
                        Spacer()
                        button
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        address
                        button
                    }
                }
            }
        }
        .modifier(PhoneBarTextSize(largest: low ? .xLarge : .accessibility1))
        .padding(.horizontal)
        .padding(.vertical, low ? 2 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        // Its wait over, wherever it was asked for, it is about to be dialled, unless it was refused
        .onChange(of: [waits ? 1 : 0, refusals]) { was, now in
            if now[1] != was[1] { tapped = false } else if now[0] < was[0] { tapped = true }
        }
        .task(id: [tapped, waits]) {
            // Again where nothing came of it
            guard tapped, !waits, (try? await Task.sleep(for: .seconds(5))) != nil else { return }
            tapped = false
        }
    }

    @ViewBuilder private var address: some View {
        if let profile {
            AddressText(host: profile.host, port: profile.port, tls: profile.tls)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var button: some View {
        let connecting = waits || tapped
        return Button {
            tapped = connect()
        } label: {
            HStack(spacing: 8) {
                if connecting { ProgressView() }
                Text(connecting ? LocalizedStringResource.connectionConnecting : .gameConnect)
            }
        }
        .buttonStyle(FilledButtonStyle())
        .disabled(connecting)
        .accessibilityLabel(connecting ? Text(.connectionConnecting) : Text(.gameConnectTo(name)))
    }
}

/// The banner under the title while a connection the player did not end is dealt with, as Android's
/// `ConnectionBanner`: lost while Mudlet dials again by itself, with Stop and Reconnect now; lost with nothing dialling
/// again, with Reconnect; failed, with the reason and Try again; or ended before it connected, with what may be wrong
/// and Try again, or Stop and Reconnect now while Mudlet tries again by itself.
struct ConnectionBannerView: View {
    let name: String
    let banner: ConnectionState
    let focused: AccessibilityFocusState<Bool>.Binding
    /// The height the words leave what is under the banner, scrolling where they are taller
    let leaves: CGFloat
    /// One row, as low as its button makes it
    let low: Bool
    let reconnect: () -> Void
    let stop: () -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // A phone on its side has the width for the button beside the words, and no height for it under them
        let layout =
            verticalSizeClass == .compact
            ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        ViewThatFits(in: .horizontal) {
            HStack {
                message
                Spacer()
                buttons
                    .fixedSize(horizontal: true, vertical: false)
            }
            layout {
                NoTallerThanContent(leaves: leaves) {
                    ScrollView {
                        message.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicatorsFlash(onAppear: true)
                }
                // In a row there: offered half the width, they would stack
                buttons
                    .fixedSize(horizontal: verticalSizeClass == .compact, vertical: false)
            }
        }
        .modifier(PhoneBarTextSize(largest: low ? .xLarge : .accessibility1))
        .padding(.horizontal)
        .padding(.vertical, low ? 2 : textSize.isAccessibilitySize ? 8 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
    }

    @ViewBuilder private var message: some View {
        Group {
            switch banner {
            case .reconnecting:
                Text(.gameBannerReconnecting(name))
            case .retrying:
                Text(.gameBannerRetrying(name))
            case .lost:
                Text(.gameBannerDropped(name))
            case .failed(let reason):
                Text(.gameBannerError(name, reason))
            case .unreachable:
                Text(.gameBannerFailed(name))
            // No banner shows for these (`ConnectionState.trouble`)
            case .noEngine, .disconnected, .connecting, .connected, .other:
                EmptyView()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityFocused(focused)
    }

    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { eachButton }
            VStack(alignment: .leading, spacing: 8) { eachButton }
        }
    }

    @ViewBuilder private var eachButton: some View {
        if banner.mudletRetries {
            Button(action: stop) {
                Text(.gameStop)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(Text(.gameStopTo(name)))
            reconnectButton(Text(.gameReconnectNow), label: Text(.gameReconnectNowTo(name)))
        } else if banner == .lost {
            reconnectButton(Text(.gameReconnect), label: Text(.gameReconnectTo(name)))
        } else {
            reconnectButton(Text(.gameTryAgain), label: Text(.gameTryAgainTo(name)))
        }
    }

    private func reconnectButton(_ title: Text, label: Text) -> some View {
        Button(action: reconnect) {
            title
        }
        .buttonStyle(FilledButtonStyle())
        .accessibilityLabel(label)
    }
}

/// The text size of the bars under a phone's title: larger, a sentence and its buttons are more than the keyboard and
/// the input line leave there. One size whatever the room, as what the banner leaves decides where the movement pad goes,
/// and that the room
struct PhoneBarTextSize: ViewModifier {
    var largest = DynamicTypeSize.accessibility1
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.horizontalSizeClass) private var width

    func body(content: Content) -> some View {
        // Or as narrow a window of an iPad
        let phone = width == .compact || height == .compact
        content.dynamicTypeSize(...(phone ? largest : .accessibility5))
    }
}

/// A scroll view as tall as what it holds, or as the room there is but for what it leaves, where one alone takes all the
/// room it is offered
private struct NoTallerThanContent: Layout {
    let leaves: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let scroll = subviews.first else { return .zero }
        let content = scroll.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        // Never less than a line of it to read and scroll by
        let room = max((proposal.height ?? .infinity) - leaves, 40)
        return CGSize(width: content.width, height: min(content.height, room))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// A button filled with the accent, its label dark on the dark appearance's light sandstone and white on the light
/// one's dark sandstone: `.borderedProminent` keeps the label white on both, too faint on the light fill.
// SwiftUI's: MudletCore has a ButtonStyle of its own, for the scripts' button bars
struct FilledButtonStyle: SwiftUI.ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.accentColor, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}
