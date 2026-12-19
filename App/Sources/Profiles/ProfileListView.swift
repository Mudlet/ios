import SwiftUI

/// The first screen: the player's games, and below them the games Mudlet's connection dialog offers that the player
/// has no profile for ("More games"), each hidden by a swipe, with the hidden ones listed again on demand.
struct ProfileListView: View {
    let games: [ListedGame]
    var profiles: [ProfileAddress] = []

    @State private var hidden = HiddenGames()
    @State private var listingHidden = false
    @State private var details: ListedGame?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var offered: [ListedGame] { ListedGames.offered(games, profiles: profiles) }

    var body: some View {
        NavigationStack {
            List {
                if profiles.isEmpty {
                    Section {
                        Text(.profilesEmpty)
                    }
                }
                Section {
                    ForEach(offered.filter { !hidden.names.contains($0.name) }) { game in
                        ListedGameRow(game: game) { details = game }
                            .swipeActions {
                                hideButton(game)
                            }
                            // A trackpad's or mouse's right click, where a swipe is a finger's
                            .contextMenu {
                                hideButton(game)
                            }
                    }
                    hiddenGames
                } header: {
                    Text(.moreGamesTitle)
                        .sectionHeading()
                }
            }
            .navigationTitle(Text(.profilesTitle))
            .sheet(item: $details) { game in
                ListedGameDetail(game: game)
            }
            .onChange(of: profiles, initial: true) {
                hidden.show(ListedGames.hiddenWithProfile(games, profiles: profiles, hidden: hidden.names))
            }
        }
    }

    @ViewBuilder private var hiddenGames: some View {
        let hiddenOffered = offered.filter { hidden.names.contains($0.name) }
        if !hiddenOffered.isEmpty {
            Button {
                withAnimation(reduceMotion ? nil : .default) { listingHidden.toggle() }
            } label: {
                if listingHidden {
                    Text(.showFewerGames)
                } else {
                    Text(.showHiddenGames(hiddenOffered.count))
                }
            }
            if listingHidden {
                ForEach(hiddenOffered) { game in
                    ListedGameRow(game: game) { details = game }
                        .swipeActions {
                            showButton(game)
                        }
                        .contextMenu {
                            showButton(game)
                        }
                        .accessibilityAction {
                            hidden.show([game.name])
                        } label: {
                            Text(.listedGameShowLabel(game.name))
                        }
                }
            }
        }
    }

    private func hideButton(_ game: ListedGame) -> some View {
        Button {
            hidden.hide(game.name)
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
                    if !game.summary.isEmpty {
                        Text(verbatim: game.summary)
                            .font(.subheadline)
                            .lineLimit(typeSize.isAccessibilitySize ? 6 : 3)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        .frame(width: height * 4, height: height)
        .padding(4)
        .background(.white, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
    }
}

#Preview {
    ProfileListView(games: ListedGames.load())
}
