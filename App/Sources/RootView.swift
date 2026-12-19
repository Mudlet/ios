import SwiftUI

struct RootView: View {
    @State private var engine = AppEngine.make()
    @State private var games = ListedGames.load()
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            ProfileListView(engine: engine, games: games, path: $path)
                .navigationDestination(for: String.self) { name in
                    if let game = engine.game(name) {
                        GameView(game: game)
                    }
                }
        }
    }
}

#Preview {
    RootView()
}
