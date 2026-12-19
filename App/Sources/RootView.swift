import MudletCore
import SwiftUI

/// The app's navigation, one split view whatever the width: in a regular width the list beside the game it opened, the
/// game given the room; on an iPhone, or an iPad window as narrow as one, the list with the game pushed over it. Its
/// one state, the game in front, survives a window resized across the two, and follows the engine's front game
/// (`OpenGames.front`), so the title above it, which is that game's, and the console under it are one game's. A switch
/// between the open games shows the game in place of the one shown, the way the list opens one.
struct RootView: View {
    @State private var engine = AppEngine.make()
    @State private var games = ListedGames.load()
    @State private var front: String?
    @State private var compactColumn = NavigationSplitViewColumn.sidebar
    @State private var columns = NavigationSplitViewVisibility.automatic
    @State private var arrival: GameArrival?
    @State private var showingGames = false
    @State private var closeRefusal: String?
    @State private var explainNotifications = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: $compactColumn) {
            ProfileListView(engine: engine, games: games, front: front, open: { showGame($0) })
        } detail: {
            NavigationStack {
                if let front, let game = engine.game(front) {
                    GameView(game: game, profile: profile(front))
                        .id(front)
                } else {
                    ContentUnavailableView {
                        Label {
                            Text(.profilesPick)
                        } icon: {
                            Image(systemName: "gamecontroller")
                        }
                    }
                }
            }
            // Here rather than on the game screen, which a close of the game in front replaces with the next, and the
            // switcher with it; the top's middle is where the title is
            .gameSwitcher(
                isPresented: $showingGames, games: engine.openGames,
                bringToFront: { _ = show($0, fromRight: nil) }, close: { close($0) }, openAnother: { showProfiles() },
                refusal: $closeRefusal, attachmentAnchor: .point(.top))
        }
        .navigationSplitViewStyle(.prominentDetail)
        .environment(engine)
        .environment(
            \.gameNavigation,
            GameNavigation(
                show: { show($0, fromRight: $1) }, showProfiles: { showProfiles() }, showGames: { showingGames = true },
                arrival: arrival,
                arrived: { arrival = nil })
        )
        .onChange(of: engine.openGames.front) { _, next in
            follow(next)
        }
        .onChange(of: scenePhase, initial: true) {
            // Inactive, as under the app switcher, still shows the game, so its lines count as seen
            engine.alerts.appState(active: scenePhase != .background)
            // A tell is silent only while the app is active, as Android's is in front
            GameNotifications.shared.appActive = scenePhase == .active
            if scenePhase == .background { GameNotifications.shared.leftForTheBackground() }
        }
        .onAppear {
            GameNotifications.shared.opened = { show($0, fromRight: nil) }
        }
        .onChange(of: engine.openGames.names) { GameNotifications.shared.gamesChanged() }
        // Shown as the app starts, as Android's MainActivity does before Android asks
        .task { explainNotifications = await GameNotifications.shared.shouldExplain() }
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
    }

    private func show(_ name: String, fromRight: Bool?) -> Bool {
        guard engine.setFront(name) else { return false }
        arrival = fromRight.map { GameArrival(name: name, fromRight: $0) }
        showGame(name, switching: true)
        return true
    }

    private func showProfiles() {
        columns = .all
        compactColumn = .sidebar
    }

    private func close(_ name: String) -> Bool {
        do {
            let wasInFront = front == name && engine.openGames.front == name
            try engine.close(name)
            // The game shown next, if this one was shown, is a switch, as on Android, where the game screen stays; only
            // a front the close moved, so no game is marked that is not shown next
            if wasInFront, let next = engine.openGames.front, next != name {
                engine.game(next)?.switchedTo = true
            }
            return true
        } catch {
            closeRefusal = String(describing: error)
            return false
        }
    }

    private func showGame(_ name: String, switching: Bool = false) {
        bringIn(name, switching: switching)
        compactColumn = .detail
        // Open another game shows the list over the game in a regular width; the game chosen goes back to the room
        columns = .automatic
    }

    /// Shows the game the engine has in front, which a close or the engine's own open may move, in the column shown;
    /// the list once none is open
    private func follow(_ next: String?) {
        if let next {
            bringIn(next, switching: false)
        } else {
            front = nil
            compactColumn = .sidebar
        }
    }

    /// Shows the game. In place of another, by the switcher, the title or a key, it is a switch, which its screen says
    /// as it shows it, as Android's does (`close` marks a close's); a game opened from the list or its editor is not,
    /// as Android's list is another screen than the game's. Only the action says which: the engine's front moves
    /// for both.
    private func bringIn(_ name: String, switching: Bool) {
        if switching, let front, front != name { engine.game(name)?.switchedTo = true }
        front = name
    }

    private func profile(_ name: String) -> Profile? {
        // The engine's names ignore case, as engine.game's lookup does
        engine.profiles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}

#Preview {
    RootView()
}
