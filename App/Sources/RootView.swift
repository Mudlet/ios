import MudletCore
import SwiftUI

/// The app's navigation: on an iPhone, or an iPad window as narrow as one, the profile list with the game pushed over
/// it; in a regular width, the list beside the game it opened, both shown in either orientation.
struct RootView: View {
    @State private var engine = AppEngine.make()
    @State private var games = ListedGames.load()
    @State private var path: [String] = []
    @State private var front: String?
    @State private var columns = NavigationSplitViewVisibility.all
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if sizeClass == .regular {
            NavigationSplitView(columnVisibility: $columns) {
                ProfileListView(engine: engine, games: games) { front = $0 }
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
            .navigationSplitViewStyle(.balanced)
        } else {
            NavigationStack(path: $path) {
                ProfileListView(engine: engine, games: games) { name in
                    if !path.contains(name) { path.append(name) }
                }
                .navigationDestination(for: String.self) { name in
                    if let game = engine.game(name) {
                        GameView(game: game, profile: profile(name))
                    }
                }
            }
        }
    }

    private func profile(_ name: String) -> Profile? {
        engine.profiles.first { $0.name == name }
    }
}

#Preview {
    RootView()
}
