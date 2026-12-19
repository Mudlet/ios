import MudletCore
import SwiftUI

/// The game screen's title (Android's `docs/multi-profile.md`, "The switcher"): the front game's name with its state
/// under it, and how many games are open when more than one, with a mark while another has unread lines or asks for the
/// player. It shows the switcher (`showGames`). VoiceOver reads it as "Aardwolf, Connected, game 2 of 3, 5 new lines in
/// other games" and offers the next and previous games as actions, which a hardware keyboard's Ctrl+Tab and
/// Ctrl+Shift+Tab are too, so the sheet is never the only way; neither wraps around.
struct GameSwitcherTitle: View {
    let games: OpenGames
    var showGames: () -> Void
    var bringToFront: (String) -> Void

    var body: some View {
        if let front = games.frontGame {
            let state = GameConnection(status: front.connection).words
            let next = games.next?.name
            let previous = games.previous?.name
            Button(action: showGames) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: front.name)
                            .font(.headline)
                            .lineLimit(1)
                        Text(verbatim: state)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if games.games.count > 1 {
                        GameCountChip(count: games.games.count, othersWaiting: games.othersWaiting)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8))
            .hoverEffect(.highlight)
            // The name keeps to one line in the navigation bar, so a long press shows it whole at the largest sizes
            .accessibilityShowsLargeContentViewer {
                Text(verbatim: front.name)
            }
            .accessibilityLabel(
                Text(
                    verbatim: GameSwitcherText.titleDescription(
                        name: front.name,
                        state: state,
                        position: games.frontPosition,
                        othersUnread: games.othersUnread,
                        othersAttention: games.games.contains { $0.name != games.front && $0.attention }
                    )
                )
            )
            .accessibilityHint(Text(.gameTitleShow))
            .accessibilityActions {
                if let next {
                    Button {
                        bringToFront(next)
                    } label: {
                        Text(.gameNext(next))
                    }
                }
                if let previous {
                    Button {
                        bringToFront(previous)
                    } label: {
                        Text(.gamePrevious(previous))
                    }
                }
            }
            .background {
                // The keyboard's way to the same games, out of sight; VoiceOver has the actions above. Each is made only
                // while it has a game to go to, so the list of shortcuts a held Command shows names a game in each
                ZStack {
                    if let next {
                        Button {
                            bringToFront(next)
                        } label: {
                            Text(.gameNext(next))
                        }
                        .keyboardShortcut(.tab, modifiers: .control)
                    }
                    if let previous {
                        Button {
                            bringToFront(previous)
                        } label: {
                            Text(.gamePrevious(previous))
                        }
                        .keyboardShortcut(.tab, modifiers: [.control, .shift])
                    }
                }
                .opacity(0)
                .frame(width: 0, height: 0)
                .clipped()
                .accessibilityHidden(true)
            }
        }
    }
}

/// How many games are open, with a mark at its corner while another has unread lines or asks for the player; the
/// title's label says both, so VoiceOver reads neither
private struct GameCountChip: View {
    let count: Int
    let othersWaiting: Bool

    var body: some View {
        Text(verbatim: count.formatted())
            .frame(minWidth: 8)
            .accentBadge(vertical: 1)
            // Room at the top trailing corner for the mark to stand out past the chip, mirrored right to left; kept
            // without the mark too, so the chip does not move as it comes and goes
            .padding(.top, 5)
            .padding(.trailing, 5)
            .overlay(alignment: .topTrailing) {
                if othersWaiting {
                    // A glyph as well as a colour: a white asterisk on red, so it is not told by its colour alone
                    Image(systemName: "asterisk.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .red)
                        .font(.caption2.bold())
                }
            }
            .accessibilityHidden(true)
    }
}
