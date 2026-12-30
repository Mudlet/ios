import MudletCore
import SwiftUI

/// The app's navigation, one split view whatever the width: in a regular width the list over the place of a game, which
/// has the room to itself once picked; on an iPhone, or an iPad window as narrow as one, the list with the game pushed
/// over it. Its one state, the game in front, survives a window resized across the two, and follows the engine's front
/// game (`OpenGames.front`), so the title above it, which is that game's, and the console under it are one game's. A
/// switch between the open games shows the game in place of the one shown, the way the list opens one.
struct RootView: View {
    let engine: AppEngine
    @State private var transfers: ProfileTransfers
    @State private var games = ListedGames.load()
    @State private var front: String?
    @State private var screens = GameScreenStates()
    @State private var compactColumn = NavigationSplitViewColumn.sidebar
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var listWidth: CGFloat = 0
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var arrival: GameArrival?
    @State private var showingGames = false
    /// About to show, once the map beside the text no longer takes the keyboard's focus
    @State private var openingGames = false
    @State private var switcherKeyboard = SwitcherKeyboard()
    /// The same, while an iPad's list is over the game
    @State private var listKeyboard = SwitcherKeyboard()
    @State private var closeRefusal: String?
    @State private var explainNotifications = false
    /// Whether the notifications are still to be explained, which the tour waits for; nil until iOS has said
    @State private var explanationDue: Bool?
    @Environment(\.launchNotices) private var launchNotices
    /// The game shown that the player is closing, until the engine moves its front off it: the game it moves to is a
    /// switch. The live engine closes after `close` returns, so `follow` sees the move, not `close`.
    @State private var closingShown: String?
    /// Each of an iPad's windows has a RootView of its own: a game is shown in the window whose list or link opened it
    @State private var window: UUID
    @State private var lateRefusal: String?
    /// Those still to be told, in turn: more than one game may not come back as the app starts
    @State private var refusalsWaiting: [String] = []
    @State private var brought = BroughtForward()
    @State private var cover = CoverProbe()
    @State private var list = CoverProbe()
    @State private var pushCheck: Task<Void, Never>?
    @State private var windowSize = CGSize.zero
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.scenePhase) private var scenePhase

    init(engine: AppEngine) {
        self.engine = engine
        let window = UUID()
        _window = State(initialValue: window)
        _transfers = State(initialValue: ProfileTransfers(engine: engine, window: window))
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: $compactColumn) {
            ProfileListView(
                engine: engine, games: games, isColumn: sizeClass == .regular,
                inView: listShown, front: front,
                window: window,
                open: { showGame($0) }, close: { try closeShowing($0) }
            )
            .coverProbe(list)
            .toolbar(removing: listButtonRemoved)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                listWidth = $0
            }
            // At the 320 points iPadOS gives it, "Find a game" is cut between Back and the bar's other buttons, and at
            // 360 it would be at the largest text size, where a bar's title is 1.22 times as wide
            .navigationSplitViewColumnWidth(min: 320, ideal: 380, max: 420)
        } detail: {
            NavigationStack {
                if let front, let game = engine.game(front) {
                    GameView(game: game, profile: engine.profile(named: front), kept: screens.state(for: game))
                        .id(front)
                } else {
                    ContentUnavailableView {
                        Label {
                            Text(.profilesPick)
                        } icon: {
                            Image(systemName: "gamecontroller")
                        }
                    }
                    .padding(.leading, listOverPlace)
                }
            }
            // Over the stack, so that it dims and holds the navigation bar too, and waits for a game's screen. Held, as
            // Android's, while the notifications' explanation asks first
            .gameTour(held: explanationDue != false, waits: tourWaits)
            // Here rather than on the game screen, which a close of the game in front replaces with the next, and the
            // switcher with it; the top's middle is where the title is
            .gameSwitcher(
                isPresented: $showingGames, games: engine.openGames, stateOf: engine.connectionState(of:),
                bringToFront: { if show($0, fromRight: nil) { FeatureCallouts.shared.dismiss(.gameSwitching) } },
                close: { close($0) },
                openAnother: {
                    // To the field typed in once an iPad's list goes
                    if sizeClass == .regular { listKeyboard.takeOver(switcherKeyboard) }
                    switcherKeyboard.forget()
                    showProfiles()
                },
                refusal: $closeRefusal, attachmentAnchor: .point(.top))
        }
        .navigationSplitViewStyle(.prominentDetail)
        // Not on the detail, which goes with the last game closed where it is a screen of its own
        .onChange(of: showingGames) { _, shown in
            if !shown { giveKeyboardBack() }
        }
        .background {
            // The whole window, whether the keyboard is up or not
            Color.clear
                .onGeometryChange(for: CGSize.self) {
                    $0.size
                } action: {
                    windowSize = $0
                }
                .ignoresSafeArea()
        }
        // Not while the app is away, when iOS lays its windows out at other sizes for its pictures of them
        .environment(\.startSizes, scenePhase == .active ? startSizes : nil)
        // Of an iPad's windows, the one in use is where a game is opened
        .onChange(of: StartSizesMeasured(value: scenePhase, window: startSizes?.window ?? ""), initial: true) {
            if scenePhase == .active, let startSizes { startSizes.keeper.uses(startSizes.window, as: window) }
        }
        .environment(engine)
        .crashReport(engine: engine)
        .environment(
            \.gameNavigation,
            GameNavigation(
                show: { show($0, fromRight: $1) }, showProfiles: { showProfiles() },
                // From the title, the game menu or the menu bar alike: the switcher is what the callout points out
                showGames: {
                    FeatureCallouts.shared.dismiss(.gameSwitching)
                    openSwitcher()
                },
                gamesShown: showingGames || openingGames || switcherKeyboard.owed, listOver: listOver,
                listHasKeys: listKeyboard.owed,
                arrival: arrival,
                arrived: { arrival = nil },
                window: window)
        )
        // Not in MudletApp's init: the engine's start waits for Qt, which would hold the launch screen meanwhile
        .task { engine.start() }
        .onChange(of: engine.openGames.front) { _, next in
            follow(next)
        }
        // With no game shown the list is all there is to act on, and `.automatic` hides it on an upright iPad. Only a
        // game picked for this window puts it away (`showGame`): one another window opened comes while it is in use
        .onChange(of: front == nil) { _, none in
            if none { columns = .all }
        }
        .onChange(of: columns) { _, shown in
            if shown == .detailOnly, sizeClass == .regular { listWentAway() }
        }
        .onChange(of: listOver) { _, over in listMoved(over: over) }
        // A window as narrow as an iPhone, widened while the player is at the list, with a game still open
        .onChange(of: sizeClass) { _, width in
            if width == .regular, compactColumn == .sidebar { columns = .all }
        }
        .onChange(of: engine.shown) {
            if let shown = engine.shown, shown.isFor(window: window) {
                // For no window in particular: the game the engine restored, as on a launch from a tap for another
                if !holds(shown.name) { showGame(shown.name, byPlayer: shown.window != nil, justOpened: true) }
            }
        }
        .onChange(of: engine.lateRefusals) { told, all in refused(all.dropFirst(told.count)) }
        .modifier(
            AsksAsItStarts(
                noticeUp: noticeUp, offered: engine.settings[AppSetting.screenReaderOffered], refusal: $lateRefusal,
                explaining: explainNotifications, explained: { explanationDue = false }, answered: pushAgainIfDropped)
        )
        .coverProbe(cover)
        .task(id: refusalsWaiting) { await sayWaitingRefusal() }
        .onAppear { GameNotifications.shared.opened = { showTapped($0) } }
        .onChange(of: engine.openGames.names) { GameNotifications.shared.gamesChanged() }
        .modifier(
            BringsGamesForward(
                brought: brought, linkShown: transfers.linkShown, closeSwitcher: closeSwitcher,
                release: release)
        )
        // Shown as the app starts, as Android's MainActivity does before Android asks, once this window's notice of how
        // the last run ended is out of the way: asked again then, as another window may have had the answer meanwhile
        .task(id: noticeUp) {
            let due = await GameNotifications.shared.shouldExplain()
            guard !Task.isCancelled else { return }
            explanationDue = due
            explainNotifications = due && !noticeUp
        }
        .alert(Text(.notificationsExplainTitle), isPresented: $explainNotifications) {
            Button {
                Task { await GameNotifications.shared.askIfNotAsked() }
            } label: {
                Text(.notificationsExplainContinue)
            }
            Button(role: .cancel) {
                GameNotifications.shared.decline()
            } label: {
                Text(.notificationsExplainNotNow)
            }
        } message: {
            Text(.notificationsExplainText)
        }
        .profileTransfers(transfers, games: games) { name in
            _ = show(name, fromRight: nil, fromGame: false)
        }
        .windowTitle(front)
        .scriptFileRequests(engine.fileRequests)
        .mapFileWindow { [engine] in engine.mapFile }
    }

    /// Once nothing else is up, or about to be as the app starts: SwiftUI drops an alert asked for under another
    private func sayWaitingRefusal() async {
        guard !refusalsWaiting.isEmpty else { return }
        var clear = 0
        while true {
            let busy = lateRefusal != nil || noticeUp || explanationDue == nil || cover.covered
            clear = busy ? 0 : clear + 1
            // One due comes a moment after the notice before it goes, but never where SwiftUI dropped it
            if clear > (explanationDue == true ? 2 : 0) { break }
            guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
        }
        lateRefusal = refusalsWaiting.removeFirst()
    }

    private func refused(_ refusals: ArraySlice<LateRefusal>) {
        for late in refusals where late.isFor(window: window) {
            // One reason for each of the games restored, as a locked Keychain, is said once
            guard late.text != lateRefusal, !refusalsWaiting.contains(late.text) else { continue }
            refusalsWaiting.append(late.text)
        }
    }

    private var startSizes: StartSizesPlace? {
        guard windowSize.width > 0, windowSize.height > 0 else { return nil }
        return StartSizesPlace(
            keeper: engine.startSizes,
            window: StartSizesKeeper.window(
                width: Double(windowSize.width), height: Double(windowSize.height),
                textSize: engine.settings[AppSetting.textSize], dynamicType: "\(dynamicType)",
                font: engine.fonts.current.choice))
    }

    /// Not over a game that is about to go, or to give its place to one the player asked for
    private var tourWaits: Bool { engine.showsAnother || front.map(engine.closes) == true }

    private var noticeUp: Bool { launchNotices?.busy == true }

    /// Whether the list shows where the game should
    private var pushDropped: Bool { sizeClass == .compact && compactColumn == .detail && list.inWindow }

    /// iOS drops a push that comes with an alert, as the notice of a crash does with the game the engine restored. The
    /// column says that the game shows all the same, and no game opened after it would show either. So looked at again
    /// as a game is shown and as those alerts go, once nothing covers the list or moves; not for longer than a moment,
    /// after which the player is at something else
    private func pushAgainIfDropped() {
        pushCheck?.cancel()
        pushCheck = Task {
            var still = 0
            // Longer with an alert that is due, which may come yet, but never where SwiftUI dropped it
            var enough: Int { explanationDue == true ? 10 : 3 }
            for _ in 0..<20 where still < enough {
                guard (try? await Task.sleep(for: .milliseconds(150))) != nil else { return }
                // Nor the one shown before while another loads
                let waits = noticeUp || !refusalsWaiting.isEmpty || engine.showsAnother
                still = waits || cover.covered || list.moving ? 0 : still + 1
            }
            guard still >= enough, pushDropped else { return }
            // SwiftUI pushes only for a change, so in two updates
            compactColumn = .sidebar
            // The second even where another look takes this one's place meanwhile
            try? await Task.sleep(for: .milliseconds(50))
            if front != nil { compactColumn = .detail }
        }
    }

    /// Switches to the open game; fromGame while another's screen, or the switcher over it, is where the player did
    private func show(_ name: String, fromRight: Bool?, fromGame: Bool = true) -> Bool {
        guard engine.setFront(name) else { return false }
        arrival = fromRight.map { GameArrival(name: name, fromRight: $0) }
        showGame(name, switching: true, fromGame: fromGame)
        return true
    }

    private func showTapped(_ name: String) -> Bool {
        // Another game's screen reads from the engine as it appears
        if engine.control.isFree { return bringForward(name) }
        guard engine.game(name) != nil else { return false }
        engine.control.whenFree("notification") {
            // As a tap made now, which may have to wait for what the player typed meanwhile
            if !bringForward(name) { GameNotifications.shared.tapped(name) }
        }
        return true
    }

    /// Switches to the open game a notification was tapped for, out from behind what this window has up, or has it wait
    /// where a game has something typed up that would go with its screen, or with the map in front of its text; false
    /// while it is not open, or loads
    private func bringForward(_ name: String) -> Bool {
        if brought.gameStays, engine.game(name) != nil {
            brought.hold(tapped: name)
            return true
        }
        guard show(name, fromRight: nil, fromGame: false) else { return false }
        brought.again(name)
        return true
    }

    /// How much of the place for a game the list is over: `.prominentDetail` lays it over the detail, its margins on
    /// both sides, where it is not a screen of its own. Not in `.detailOnly`, a game picked and still opening.
    private var listOverPlace: CGFloat {
        sizeClass == .regular && (columns == .all || columns == .doubleColumn) ? listWidth + 20 : 0
    }

    private var listOver: Bool { sizeClass == .regular && listShown }
    private var listShown: Bool { sizeClass == .regular ? columns != .detailOnly : compactColumn == .sidebar }

    private func closeSwitcher() {
        openingGames = false
        showingGames = false
    }

    private func openSwitcher() {
        guard !showingGames, !openingGames else { return }
        guard PadConditions.shared.hardwareKeyboard, cover.keysInWindow != nil else {
            switcherKeyboard.lend(from: cover, listShown: listShown)
            showingGames = true
            return
        }
        // The field, or the caret, gives its keys up only once the map cannot take them (`mapYieldsKeys`), and before
        // the switcher is up: later, the arrows would go to the fields under it
        openingGames = true
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            // The game menu it was asked from may still be going
            for _ in 0..<10 where openingGames && cover.covered { try? await Task.sleep(for: .milliseconds(100)) }
            // Called off, or something else came up first, which would swallow it
            let asked = openingGames && !cover.covered
            openingGames = false
            guard asked else { return }
            switcherKeyboard.lend(from: cover, listShown: listShown)
            showingGames = true
        }
    }

    /// An iPad's list is over the game, whose field typed in would keep a hardware keyboard's arrows from it: lent to the
    /// list, and given back as it goes. Not with VoiceOver, whose place on the screen the focus moves
    private func listMoved(over: Bool) {
        if over {
            // Come again before the field had them back
            listKeyboard.hold()
            if front != nil, !cover.covered, !UIAccessibility.isVoiceOverRunning,
                !(cover.typingInWindow is UISearchTextField)
            {
                listKeyboard.lend(from: cover, listShown: true)
            }
        } else if front == nil {
            listKeyboard.forget()
        } else if listShown {
            // The window narrowed with the list in it, and may widen again
            listKeyboard.hold()
        } else {
            // The list's search goes with it, and would seem to be where the player went
            (cover.typing as? UISearchTextField)?.resignFirstResponder()
            guard !UIAccessibility.isVoiceOverRunning else { return listKeyboard.forget() }
            // After the tour too, which the list's Help and about may have asked for: it comes well within that, or waits
            // for something that may not
            let tourBy = Date.now + 5
            let waits = {
                front.map(engine.closes) == true || GameTourShown(defaults: .standard).due && Date.now < tourBy
            }
            listKeyboard.giveBack(over: cover, listShown: false, always: true, closing: waits) {
                opened(front, toPassword: true)
            }
        }
    }

    /// To the field typed in as the switcher opened, or the shown game's line where that has gone or the caret had them
    private func giveKeyboardBack() {
        let closing = { front.map(engine.closes) ?? false }
        switcherKeyboard.giveBack(over: cover, listShown: listShown, closing: closing) {
            guard let front, let game = engine.game(front) else { return }
            screens.state(for: game).takesKeyboard = true
        }
    }

    /// The bar's button that puts the list away, which with no game shown would only bring it back (`listWentAway`)
    private var listButtonRemoved: ToolbarDefaultItemKind? { front == nil ? .sidebarToggle : nil }

    private func listWentAway() {
        if front == nil {
            // By a tap beside it, or as a second window opens: there is nothing else to act on
            columns = .all
        } else {
            // A window narrowed then has the game, not the list
            compactColumn = .detail
        }
    }

    private func showProfiles() {
        columns = .all
        compactColumn = .sidebar
    }

    private func close(_ name: String) -> Bool {
        do {
            try closeShowing(name)
            return true
        } catch {
            closeRefusal = String(describing: error)
            return false
        }
    }

    /// Closes the game, marking it as the one shown when it is, so the game the engine moves to is a switch (`follow`)
    private func closeShowing(_ name: String) throws {
        // Only a front the close moves: the engine's can differ from the game shown
        closingShown = front == name && engine.openGames.front == name ? name : nil
        do {
            try engine.close(name)
        } catch {
            closingShown = nil
            throw error
        }
    }

    /// Whether the game waits for a form in the place of its screen: it may have loaded long after it was asked for, or
    /// come to the front in another window, with something typed here meanwhile that would go
    private func holds(_ name: String) -> Bool {
        guard brought.gameStays, let front, front.caseInsensitiveCompare(name) != .orderedSame,
            engine.game(front) != nil
        else { return false }
        brought.hold(front: name)
        return true
    }

    /// Nothing typed holds a game back any more
    private func release(_ held: BroughtForward.Held) {
        if case .tapped(let game) = held, engine.game(game) != nil {
            // One still loading is waited for
            if !showTapped(game) { GameNotifications.shared.tapped(game) }
        } else if let next = engine.openGames.front, next != front {
            // Else a tap from before it had loaded would bring it up again later
            _ = GameNotifications.shared.shown(next, byPlayer: false)
            screens.map.placement.inFront = false
            follow(next)
            opened(next)
        }
    }

    /// The game's input line is to have a hardware keyboard, once nothing is in the way
    private func opened(_ name: String?, toPassword: Bool = false) {
        guard let game = name.flatMap(engine.game) else { return }
        screens.state(for: game).openedByPlayer(from: cover.typing, toPassword: toPassword)
    }

    private func showGame(
        _ name: String, switching: Bool = false, fromGame: Bool = false, byPlayer: Bool = true, justOpened: Bool = false
    ) {
        if byPlayer { _ = brought.takeHeld() }
        // The game under the list: the field typed in there has its keys back as the list goes
        let again = front == name && listOver && listKeyboard.owed
        if !again { listKeyboard.forget() }
        if GameNotifications.shared.shown(name, byPlayer: byPlayer) { brought.again(name) }
        // A game come to from elsewhere than another's screen shows its text: from the list, though it is the one that
        // was shown, as Android's list is another screen than the game's
        if !fromGame {
            screens.map.placement.inFront = false
            // Not the one in view, as a tap on its notification finds it: the player may be typing elsewhere on its
            // screen. One just opened may be in view by now, by `follow`
            if byPlayer, !again, justOpened || front != name || listShown { opened(name) }
        } else if front != name, let game = engine.game(name) {
            screens.state(for: game).takesKeyboard = true
        }
        bringIn(name, switching: switching)
        compactColumn = .detail
        pushAgainIfDropped()
        // Not `.automatic`, which keeps the list over the game on an iPad held sideways, dimming it
        columns = .detailOnly
    }

    /// Shows the game the engine has in front, which a close or the engine's own open may move, in the column shown;
    /// the list once none is open
    private func follow(_ next: String?) {
        // Only once the closed game has gone: a close the engine refused later, or another game's open landing first,
        // moves the front for another reason
        let closed = closingShown.flatMap { engine.openGames.game($0) == nil ? $0 : nil }
        closingShown = nil
        // A game opening moves the front to it, but one a connect loads is shown once loaded (`AppEngine.shown`): its
        // screen would wait for the load. The list meanwhile, in place of the game shown that closed
        if let next, engine.awaitsLoad(next) {
            if closed != nil || front.map({ engine.game($0) == nil }) == true {
                front = nil
                compactColumn = .sidebar
            }
            return
        }
        if let next, holds(next) { return }
        if let next {
            // The game shown next after a close of the one shown is a switch, as on Android, where the screen stays
            bringIn(next, switching: closed != nil && closed != next)
        } else {
            front = nil
            compactColumn = .sidebar
        }
    }

    /// Shows the game. In place of another, by the switcher, the title or a key, it is a switch, which its screen says
    /// as it shows it, as Android's does, and so is the game a close of the one shown leaves in front (`follow`); a
    /// game opened from the list or its editor is not, as Android's list is another screen than the game's. Only the
    /// action says which: the engine's front moves for both.
    private func bringIn(_ name: String, switching: Bool) {
        if switching, let front, front != name { engine.game(name)?.switchedTo = true }
        front = name
    }
}

/// What the app asks as it starts, kept out of RootView's body, which is as much as the compiler takes: `answered` as
/// each is, since the push of a game that came with it may have been dropped
private struct AsksAsItStarts: ViewModifier {
    let noticeUp: Bool
    /// The list's own question (`ScreenReaderOffer`)
    let offered: Bool
    @Binding var refusal: String?
    let explaining: Bool
    let explained: () -> Void
    let answered: () -> Void

    func body(content: Content) -> some View {
        content
            .refusalAlert($refusal)
            .onChange(of: noticeUp) { _, up in
                if !up { answered() }
            }
            .onChange(of: refusal == nil) { _, none in
                if none { answered() }
            }
            .onChange(of: offered) { answered() }
            .onChange(of: explaining) { _, shown in
                guard !shown else { return }
                explained()
                answered()
            }
    }
}

#Preview {
    RootView(engine: .make(fake: true))
}
