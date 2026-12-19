import MudletCore
import SwiftUI

/// The game screen: the title with the connection's state, which switches games, the banner after a drop, the main
/// console's text in its colours, which follows the newest line until the player scrolls back, with Jump to newest, and
/// the input line with its history. VoiceOver says new text as it comes.
struct GameView: View {
    let game: GameSession
    let profile: Profile?

    @State private var atBottom = true
    @State private var searching = false
    @State private var search = ConsoleSearch()
    @State private var searchFound: Int?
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
    @State private var unseen = 0
    // ⌘↓ on the input line, which is outside the console's ScrollViewReader: each one scrolls to the newest
    @State private var jumpRequests = 0
    @State private var padFitsOverText = true
    @State private var padOverText: PxRect?
    @State private var padUnderLine: CGFloat = 0
    @State private var refusal: String?
    @State private var screen = UUID()
    /// Where the player put the profile's map: in front of the console, or put away beside it (MapPlacement)
    @State private var mapPlacement = MapPlacement()
    /// Whether the map fits beside the text, as the map's layers measure it (MapFitsBeside)
    @State private var mapFits = false
    @State private var cornerHidden = false
    /// What the scripts' windows, bars and borders draw over the console and round it, which the map in its corner
    /// keeps clear of
    @State private var windowsOverConsole: [CGRect] = []
    @State private var scriptMapperDrawn = false
    private var mapInFront: Bool { mapPlacement.place(fits: mapFits) == .inFront }
    /// Whether this screen presents something over itself, which the tour waits for
    private var presenting: Bool {
        aboutShown || settingsShown || scriptsShown || extrasShown || selectingLines || filesPicking
            || game.secureOffered || game.refusedCertificate != nil
    }
    @State private var settingsShown = false
    @State private var scriptsShown = false
    /// Whether the library's cover is up, which an ask swallowed by a presentation this screen cannot see leaves false
    @State private var scriptsUp = false
    @State private var packagesShown = false
    @State private var packagesUp = false
    /// Where the settings open: set by the certificate question's "Game settings", and shown once the question's
    /// sheet has gone
    @State private var settingsOpening: SettingsDestination?
    @AccessibilityFocusState private var bannerFocused: Bool
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(AppEngine.self) private var engine
    @Environment(\.gameNavigation) private var navigation
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        BoundKeys(game: game) {
            VStack(spacing: 0) {
                if let banner = game.banner {
                    ConnectionBannerView(
                        name: game.name, banner: banner, focused: $bannerFocused,
                        reconnect: { game.reconnect(to: profile) }, stop: { game.disconnect() })
                }
                if searching {
                    ConsoleSearchBar(
                        lines: SearchedLines(game.lines, linesAdded: game.linesAdded), search: $search,
                        onFound: { found in
                            searchFound = found
                            searchSteps += 1
                        }, onClose: { searching = false }, focusRequests: searchFocusRequests)
                }
                GameMapLayers(
                    model: game.mapModel, foreground: colors.foreground.rgb, background: colors.background.rgb,
                    behindText: game.settings.value(AppSetting.mapBehindText),
                    inCorner: game.settings.value(AppSetting.mapInCorner),
                    besideText: game.settings.value(AppSetting.mapBesideText),
                    scriptMapper: MapPlacement.scriptMapperShown(game.scriptWindows.state.windows),
                    scriptMapperDrawn: scriptMapperDrawn,
                    placement: $mapPlacement, windows: windowsOverConsole,
                    hideCorner: {
                        engine.settings.set(AppSetting.mapInCorner, false)
                        cornerHidden = true
                    }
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
                                    game: game, spare: padUnderLine, fits: $padFitsOverText, placed: $padOverText)
                            }
                            // The map in front and the map beside show the download in their own bar. At the top,
                            // where Android's is at the bottom: the pad over the text and the jump to the newest line
                            // are there
                            if mapPlacement.place(fits: mapFits) == .none {
                                VStack(spacing: 0) {
                                    MapAutoDownloadNotice(auto: game.mapAutoDownload, model: game.mapModel)
                                    MapCornerHiddenNotice(shown: $cornerHidden) {
                                        engine.settings.set(AppSetting.mapInCorner, true)
                                    }
                                }
                            }
                        }
                    }
                }
                // The action is not isolated to the main actor in the SDK, though SwiftUI calls it there
                .onPreferenceChange(MapFitsBeside.self) { fits in MainActor.assumeIsolated { mapFits = fits } }
                .onPreferenceChange(WindowsOverConsole.self) { rects in
                    MainActor.assumeIsolated { windowsOverConsole = rects }
                }
                .onPreferenceChange(ScriptMapperDrawn.self) { drawn in
                    MainActor.assumeIsolated { scriptMapperDrawn = drawn }
                }
                Divider()
                GameInputArea(
                    game: game, onJumpToNewest: atBottom ? nil : { jumpRequests += 1 },
                    padFitsOverText: padFitsOverText && !mapInFront,
                    padHeight: $padUnderLine
                )
                .tourTarget(.inputLine)
            }
        }
        .tourScreen(ready: !presenting)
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
                    games: engine.openGames, stateOf: engine.connectionState(of:),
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
                MapToggleButton(placement: $mapPlacement, fits: mapFits)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    // The title bar's map button too, where a hardware keyboard's menu or VoiceOver reaches it here
                    Button {
                        mapPlacement = mapPlacement.toggled(fits: mapFits)
                    } label: {
                        Label {
                            Text(.appMapShow)
                        } icon: {
                            Image(systemName: "map")
                        }
                    }
                    .accessibilityIdentifier(AccessibilityIDs.gameMenuMap)
                    Button {
                        searching = true
                        searchFocusRequests += 1
                    } label: {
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
                            Text(.gameReconnect)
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
                                Text(.gameDisconnect)
                            }
                        } icon: {
                            Image(systemName: "xmark.circle")
                        }
                    }
                    // Mudlet's retries are stopped by it too, between their attempts
                    .disabled(!game.connectionState.canDisconnect)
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
                GameSession.post(text, assertive: false)
            }
        }
        // The game's own status rather than `OpenGames`', which would draw the screen again for every line of every game
        .onChange(of: game.connectionState) { _, now in
            if let text = GameSwitcherText.connectionAnnouncement(
                name: game.name, was: heardConnection, now: now, bannerShown: game.banner != nil)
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
            if banner == nil {
                bannerFocused = false
            } else {
                Task { if game.banner != nil { bannerFocused = true } }
            }
        }
        .onChange(of: game.clears) {
            search.queryChanged(search.query)
            searchFound = nil
        }
        // None while the library or the package manager is up: the menu's keys would act on the game behind it, and a
        // presentation asked for then is not shown, its flag left set
        .focusedSceneValue(
            \.gameScreen,
            scriptsUp || packagesUp
                ? nil
                : GameScreenActions(
                    game: game, profile: profile,
                    search: {
                        searching = true
                        searchFocusRequests += 1
                    },
                    games: engine.openGames.names, showGames: navigation.showGames, switchTo: { switchTo($0) },
                    openScripts: { openScripts() }, covered: { cover.covered })
        )
        .coverProbe(cover)
        // The whole screen, as Android's: the Lua field wants the room, and the library has a Done of its own
        .fullScreenCover(isPresented: $scriptsShown) {
            ScriptLibraryView(library: game.scripts, variables: game.variables, errors: game.errors)
                .onAppear { scriptsUp = true }
                .onDisappear { scriptsUp = false }
        }
        .sheet(isPresented: $extrasShown) { GameExtrasSheet(game: game) }
        .aboutScreen(isPresented: $aboutShown, engine: engine)
        // Not nil while the library or the package manager is up, which would leave the key to the profile list's,
        // whose About cannot show over it: blocked instead, so the menu's item is disabled. Not under anything else
        // presented over this screen either, the history say, which would drop it and leave its flag set.
        .focusedSceneValue(\.openAbout, { if !cover.covered { aboutShown = true } })
        .focusedSceneValue(\.aboutBlocked, scriptsUp || packagesUp)
        .sheet(isPresented: $selectingLines) { SelectLinesSheet(game: game) }
        // The whole screen, as Android's package manager is a screen of its own
        .fullScreenCover(isPresented: $packagesShown) {
            PackagesView(
                game: game.name, manager: game.packages, repository: game.repository,
                downloads: GameSession.packageDownloads, windows: game.scriptWindows
            )
            .onAppear { packagesUp = true }
            .onDisappear { packagesUp = false }
        }
        .onDisappear { game.setAnnouncer(nil, screen: screen) }
        .alert(
            Text(.secureOfferTitle),
            // The alert's own closing changes nothing: each button says what it does, "Not now" (Escape too)
            // putting it away
            isPresented: Binding(get: { game.secureOffered }, set: { _ in })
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
            item: Binding(get: { game.refusedCertificate.map(IdentifiedCertificate.init) }, set: { _ in }),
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
                cancel: { game.dismissCertificate(item.certificate) })
        }
        .settingsScreen(
            isPresented: $settingsShown, settings: engine.settings, game: game.settings, opening: settingsOpening
        )
        .onChange(of: settingsShown) { if !settingsShown { settingsOpening = nil } }
        .refusalAlert($refusal)
    }

    /// Asked for while something this screen cannot see is presented over it (the history sheet, a pad or map
    /// dialog), the cover is not shown and its flag stays set: set again on a later turn, so the next ask, the button's
    /// or the key's, shows it
    private func openScripts() {
        guard scriptsShown else {
            scriptsShown = true
            return
        }
        scriptsShown = false
        Task { scriptsShown = true }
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

    private var console: some View {
        let blinkText = game.blinkText
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(game.lines) { line in
                        ConsoleLineText(
                            text: line.text.isEmpty ? " " : line.text, runs: line.runs, colors: colors,
                            blinkText: blinkText
                        )
                        .consoleLineMenu(line.text) {
                            searching = true
                            searchFocusRequests += 1
                        }
                        .id(line.id)
                        .accessibilityIdentifier(AccessibilityIDs.consoleLine)
                        .accessibilityHidden(line.text.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if let tail = game.tailLine {
                        ConsoleLineText(text: tail.text, runs: tail.runs, colors: colors, blinkText: blinkText)
                            .consoleLineMenu(tail.text) {
                                searching = true
                                searchFocusRequests += 1
                            }
                            .id(tail.id)
                            .accessibilityIdentifier(AccessibilityIDs.consoleLine)
                    }
                }
                .font(.system(.body, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
            }
            // Behind the console and out to the screen's sides: the ShapeStyle background would run under the bars too,
            // which keep the system's colours
            .background { Color(colors.background).ignoresSafeArea(edges: .horizontal) }
            .defaultScrollAnchor(.bottom)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                // Text that fits the view is all at the bottom, wherever the offset puts it: on a short console the
                // offset read as scrolled back, and Jump to newest showed over text all in view
                geometry.contentSize.height <= geometry.visibleRect.height
                    || geometry.visibleRect.maxY >= geometry.contentSize.height - 24
            } action: { _, bottom in
                atBottom = bottom
                if bottom { unseen = 0 }
            }
            .onChange(of: jumpRequests) { jumpToNewest(proxy) }
            .onChange(of: searchSteps) {
                if let searchFound { proxy.scrollTo(searchFound, anchor: .center) }
            }
            // By the lines added, not those kept: once the oldest are dropped as new ones come, the count kept stays
            .onChange(of: game.linesAdded) { old, new in
                if atBottom {
                    scrollToNewest(proxy)
                } else {
                    unseen += max(new - old, 0)
                }
            }
            .overlay {
                if !atBottom {
                    JumpPlace(clearOf: padOverText) {
                        Button {
                            jumpToNewest(proxy)
                        } label: {
                            Label {
                                unseen > 0 ? Text(.gameJumpToNewestCount(unseen)) : Text(.gameJumpToNewest)
                            } icon: {
                                Image(systemName: "arrow.down")
                            }
                        }
                        .buttonStyle(SeeThroughButtonStyle())
                        .keyboardShortcut(.downArrow, modifiers: .command)
                    }
                }
            }
        }
    }

    /// The console's own colours, where a run sets none; the screen around it keeps the system's, as on Android
    private var colors: ConsoleColors {
        ConsoleColors.of(game.statuses["consoleColors"])
    }

    private func answerSecureOffer(_ accept: Bool) {
        do {
            try game.answerSecureOffer(accept)
        } catch {
            refusal = String(describing: error)
        }
    }

    private func jumpToNewest(_ proxy: ScrollViewProxy) {
        scrollToNewest(proxy)
        unseen = 0
    }

    private func scrollToNewest(_ proxy: ScrollViewProxy) {
        if let last = game.tailLine?.id ?? game.lines.last?.id {
            proxy.scrollTo(last, anchor: .bottom)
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

/// The banner under the title while a connection the player did not end is dealt with, as Android's
/// `ConnectionBanner`: lost while Mudlet dials again by itself, with Stop and Reconnect now; lost with nothing dialling
/// again, with Reconnect; failed, with the reason and Try again; or ended before it connected, with what may be wrong
/// and Try again, or Stop and Reconnect now while Mudlet tries again by itself.
struct ConnectionBannerView: View {
    let name: String
    let banner: ConnectionState
    let focused: AccessibilityFocusState<Bool>.Binding
    let reconnect: () -> Void
    let stop: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                message
                Spacer()
                buttons
            }
            VStack(alignment: .leading, spacing: 8) {
                message
                buttons
            }
        }
        .padding()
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
        .accessibilityFocused(focused)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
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
    }

    private func reconnectButton(_ title: Text, label: Text) -> some View {
        Button(action: reconnect) {
            title
        }
        .buttonStyle(FilledButtonStyle())
        .accessibilityLabel(label)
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

/// The jump to the newest line, jump, where `JumpSpot` puts it in the console: its bottom end corner, or clear of the
/// movement pad over the text, clearOf, in the console's space from its left
private struct JumpPlace<Jump: View>: View {
    let clearOf: PxRect?
    @ViewBuilder let jump: Jump

    @Environment(\.layoutDirection) private var direction
    @State private var size = CGSize.zero

    private let margin = 16

    var body: some View {
        GeometryReader { geometry in
            let spot = JumpSpot.jumpSpot(
                area: Size(width: Int(geometry.size.width), height: Int(geometry.size.height)),
                jump: Size(width: Int(size.width.rounded(.up)), height: Int(size.height.rounded(.up))), margin: margin,
                ltr: direction == .leftToRight, clearOf: clearOf)
            jump
                .environment(\.layoutDirection, direction)
                .onGeometryChange(for: CGSize.self) {
                    $0.size
                } action: {
                    size = $0
                }
                .offset(x: Double(spot.x), y: Double(spot.y))
        }
        // The spot is from the console's left, as the pad's place is, in a language written from the right too
        .environment(\.layoutDirection, .leftToRight)
    }
}
