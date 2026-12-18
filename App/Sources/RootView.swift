import SwiftUI

struct RootView: View {
    @State private var games = ListedGames.load()

    var body: some View {
        ProfileListView(games: games)
    }
}

#Preview {
    RootView()
}
