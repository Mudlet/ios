import MudletCore
import SwiftUI

/// The app's navigation, one split view whatever the width: in a regular width the list beside the game it opened, the
/// game given the room; on an iPhone, or an iPad window as narrow as one, the list with the game pushed over it. Its
/// one state, the game in front, survives a window resized across the two.
struct RootView: View {
    @State private var engine = AppEngine.make()
    @State private var games = ListedGames.load()
    @State private var front: String?
    @State private var compactColumn = NavigationSplitViewColumn.sidebar

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            ProfileListView(engine: engine, games: games, front: front) { name in
                front = name
                compactColumn = .detail
            }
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
    }

    private func profile(_ name: String) -> Profile? {
        // The engine's names ignore case, as engine.game's lookup does
        engine.profiles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}

#Preview {
    RootView()
}
