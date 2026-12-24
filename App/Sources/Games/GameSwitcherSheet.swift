import MudletCore
import SwiftUI

/// The game switcher (Android's `docs/multi-profile.md`, "The switcher"): a row for each open game in the order opened,
/// with its state as its banner has it (`stateOf`), its unread lines and whether it asks for the player, which brings
/// it to the front (`bringToFront`) or closes it (`close`), after asking while that would end a connection, one on its
/// way, or Mudlet's reconnecting and retrying (`ConnectionState.live`); then "Open another game" (`openAnother`), which
/// says why not once `OpenGames.most` are open. Choosing a game or another closes the sheet. RootView presents it with
/// `gameSwitcher(isPresented:games:stateOf:...)` over the game screen, pointing at its title.
struct GameSwitcherSheet: View {
    let games: OpenGames
    /// An open game's connection as its banner shows it (`AppEngine.connectionState(of:)`)
    var stateOf: (OpenGame) -> ConnectionState
    var bringToFront: (String) -> Void
    /// Closes the game; false when the engine refused, which the presenter says why
    var close: (String) -> Bool
    var openAnother: () -> Void

    @Environment(\.dismiss) private var dismiss
    /// The game whose close waits for the player to confirm it
    @State private var closing: String?
    @AccessibilityFocusState private var focus: OpenGameFocus?
    @FocusState private var listHeld: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(games.games) { game in
                        let state = stateOf(game)
                        OpenGameRow(
                            game: game,
                            state: state,
                            isFront: game.name == games.front,
                            bringToFront: {
                                bringToFront(game.name)
                                dismiss()
                            },
                            close: { OpenGameRow.close(game.name, live: state.live, asking: $closing, now: closeNow) },
                            focus: $focus
                        )
                    }
                }
                Section {
                    OpenAnotherGame(full: !games.canOpenAnother) {
                        openAnother()
                        dismiss()
                    }
                    .accessibilityFocused($focus, equals: .openAnother)
                }
            }
            .focused($listHeld)
            .onAppear {
                SwitcherProbe.trace("appears")
                let fix = SwitcherProbe.fix
                if fix == "resign" || fix == "both" { SwitcherProbe.resign() }
                if fix == "focused" || fix == "both" { listHeld = true }
                if fix == "late" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { SwitcherProbe.resign() }
                }
            }
            .onKeyPress(phases: .down) {
                SwitcherProbe.trace("list key \($0.key.character.unicodeScalars.first?.value ?? 0)")
                return .ignored
            }
            .accessibilityIdentifier(AccessibilityIDs.gameSwitcher)
            .navigationTitle(Text(.gamesTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label {
                            Text(.gamesClose)
                        } icon: {
                            Image(systemName: "xmark")
                        }
                        .labelStyle(.iconOnly)
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
            .closeGameQuestion($closing, close: closeNow)
        }
    }

    /// Closes the game, then gives VoiceOver's focus to the row that takes its place, as the closed row's goes with
    /// it, and says the game closed over what the new focus reads
    private func closeNow(_ name: String) {
        let names = games.games.map(\.name)
        guard close(name) else { return }
        if let after = OpenGameRow.focusAfterClosing(name, in: names) {
            focus = .game(after)
        } else {
            focus = .openAnother
        }
        announceGameClosed(name)
    }
}

extension View {
    /// Shows the game switcher from this view: a popover pointing at `attachmentAnchor` where there is room, as on an
    /// iPad, and a sheet at compact width, as on a phone. A close the engine refuses says why over the switcher, as
    /// an alert from this view would wait for it to go.
    func gameSwitcher(
        isPresented: Binding<Bool>,
        games: OpenGames,
        stateOf: @escaping (OpenGame) -> ConnectionState,
        bringToFront: @escaping (String) -> Void,
        close: @escaping (String) -> Bool,
        openAnother: @escaping () -> Void,
        refusal: Binding<String?>,
        attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds)
    ) -> some View {
        popover(isPresented: isPresented, attachmentAnchor: attachmentAnchor) {
            GameSwitcherSheet(
                games: games, stateOf: stateOf, bringToFront: bringToFront, close: close, openAnother: openAnother
            )
            .refusalAlert(refusal)
            // A popover takes its content's ideal size, which a List has none of
            .frame(idealWidth: 400, idealHeight: 540)
            .presentationCompactAdaptation(.sheet)
        }
    }
}

/// An open game's bell while it asks for the player, and its count of unread lines, "99+" past 99. VoiceOver reads
/// neither: the row's label says them.
struct GameBadges: View {
    let unread: Int
    let attention: Bool

    var body: some View {
        HStack(spacing: 8) {
            if attention {
                Image(systemName: "bell.fill")
                    .foregroundStyle(.red)
            }
            if let badge = GameSwitcherText.badge(unread: unread) {
                Text(verbatim: badge)
                    .accentBadge(vertical: 2)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The sheet's last row, which says why it is off once as many games are open as the engine opens
private struct OpenAnotherGame: View {
    let full: Bool
    var openAnother: () -> Void

    var body: some View {
        Button(action: openAnother) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(.gameOpenAnother)
                    if full {
                        Text(.gameOpenAnotherFull(OpenGames.most))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: "plus")
            }
        }
        .disabled(full)
    }
}

extension View {
    /// Bold caption numbers on a capsule of the accent colour, as the switcher's badges and the title's chip show them
    func accentBadge(vertical: CGFloat) -> some View {
        modifier(AccentBadge(vertical: vertical))
    }
}

private struct AccentBadge: ViewModifier {
    let vertical: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .font(.caption.bold())
            .monospacedDigit()
            // The accent is dark gold in light mode and light gold in dark mode (Assets' AccentColor): white on the
            // light one is 1.9:1, black on it 11:1, and white on the dark one 5.9:1
            .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
            .padding(.horizontal, 6)
            .padding(.vertical, vertical)
            .background(Capsule().fill(Color.accentColor))
    }
}
