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
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: $compactColumn) {
            ProfileListView(engine: engine, games: games, front: front, open: showGame)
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
        }
        .navigationSplitViewStyle(.prominentDetail)
        .environment(engine)
        .environment(
            \.gameNavigation,
            GameNavigation(
                show: { name, fromRight in
                    guard engine.setFront(name) else { return false }
                    arrival = fromRight.map { GameArrival(name: name, fromRight: $0) }
                    showGame(name)
                    return true
                },
                showProfiles: {
                    columns = .all
                    compactColumn = .sidebar
                },
                arrival: arrival, arrived: { arrival = nil })
        )
        .onChange(of: engine.openGames.front) { _, next in
            follow(next)
        }
        .onChange(of: scenePhase, initial: true) {
            // Inactive, as under the app switcher, still shows the game, so its lines count as seen
            engine.openGames.appActive = scenePhase != .background
        }
    }

    private func showGame(_ name: String) {
        front = name
        compactColumn = .detail
    }

    /// Shows the game the engine has in front, which a close or the engine's own open may move, in the column shown;
    /// the list once none is open
    private func follow(_ next: String?) {
        if let next {
            front = next
        } else {
            front = nil
            compactColumn = .sidebar
        }
    }

    private func profile(_ name: String) -> Profile? {
        // The engine's names ignore case, as engine.game's lookup does
        engine.profiles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}

#Preview {
    RootView()
}
