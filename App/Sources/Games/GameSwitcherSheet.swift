import MudletCore
import SwiftUI

/// The game switcher (Android's `docs/multi-profile.md`, "The switcher"): a row for each open game in the order opened,
/// with its state, its unread lines and whether it asks for the player, which brings it to the front
/// (`bringToFront`) or closes it (`close`), after asking while it is connected; then "Open another game"
/// (`openAnother`), which says why not once `OpenGames.most` are open. Choosing a game or another closes the sheet.
/// RootView presents it with `gameSwitcher(isPresented:games:bringToFront:close:openAnother:refusal:attachmentAnchor:)`
/// over the game screen, pointing at its title.
struct GameSwitcherSheet: View {
    let games: OpenGames
    var bringToFront: (String) -> Void
    /// Closes the game; false when the engine refused, which the presenter says why
    var close: (String) -> Bool
    var openAnother: () -> Void

    @Environment(\.dismiss) private var dismiss
    /// The game whose close waits for the player to confirm it
    @State private var closing: String?
    @AccessibilityFocusState private var focus: SwitcherFocus?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(games.games) { game in
                        GameSwitcherRow(
                            game: game,
                            isFront: game.name == games.front,
                            bringToFront: {
                                bringToFront(game.name)
                                dismiss()
                            },
                            close: {
                                if ConnectionState(openGame: game).live {
                                    closing = game.name
                                } else {
                                    closeNow(game.name)
                                }
                            },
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
            .confirmationDialog(
                Text(.gameCloseTitle(closing ?? "")),
                isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } }),
                titleVisibility: .visible,
                presenting: closing
            ) { name in
                Button(role: .destructive) {
                    closing = nil
                    closeNow(name)
                } label: {
                    Text(.gameCloseConfirm)
                }
            } message: { _ in
                Text(.gameCloseText)
            }
        }
    }

    /// Closes the game, then gives VoiceOver's focus to the row that takes its place, as the closed row's goes with
    /// it, and says the game closed over what the new focus reads
    private func closeNow(_ name: String) {
        let names = games.games.map(\.name)
        guard close(name) else { return }
        if let after = Self.focusAfterClosing(name, in: names) {
            focus = .game(after)
        } else {
            focus = .openAnother
        }
        var announcement = AttributedString(String(localized: .gameClosed(name)))
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
    }

    /// The game whose row takes the focus once `name`'s closes: the one after it, else the one before, else none
    static func focusAfterClosing(_ name: String, in names: [String]) -> String? {
        guard let index = names.firstIndex(of: name) else { return nil }
        if names.indices.contains(index + 1) { return names[index + 1] }
        return index > 0 ? names[index - 1] : nil
    }
}

/// Where VoiceOver's focus goes in the switcher once a game closes
private enum SwitcherFocus: Hashable {
    case game(String)
    case openAnother
}

extension View {
    /// Shows the game switcher from this view: a popover pointing at `attachmentAnchor` where there is room, as on an
    /// iPad, and a sheet at compact width, as on a phone. A close the engine refuses says why over the switcher, as
    /// an alert from this view would wait for it to go.
    func gameSwitcher(
        isPresented: Binding<Bool>,
        games: OpenGames,
        bringToFront: @escaping (String) -> Void,
        close: @escaping (String) -> Bool,
        openAnother: @escaping () -> Void,
        refusal: Binding<String?> = .constant(nil),
        attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds)
    ) -> some View {
        popover(isPresented: isPresented, attachmentAnchor: attachmentAnchor) {
            GameSwitcherSheet(games: games, bringToFront: bringToFront, close: close, openAnother: openAnother)
                .refusalAlert(refusal)
                // A popover takes its content's ideal size, which a List has none of
                .frame(idealWidth: 400, idealHeight: 540)
                .presentationCompactAdaptation(.sheet)
        }
    }
}

/// An open game: its name, state and badges, which brings it to the front, marked while it is; then its close button
private struct GameSwitcherRow: View {
    let game: OpenGame
    let isFront: Bool
    var bringToFront: () -> Void
    var close: () -> Void
    var focus: AccessibilityFocusState<SwitcherFocus?>.Binding

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let state = ConnectionState(openGame: game).words
        HStack(spacing: 12) {
            Button(action: bringToFront) {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .opacity(isFront ? 1 : 0)
                        .accessibilityHidden(true)
                    // At the accessibility sizes the badges go under the name, which then has the row's width
                    let layout =
                        dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: game.name)
                                .font(.body)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                            Text(verbatim: state)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        GameBadges(unread: game.unread, attention: game.attention)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8))
            .hoverEffect(.highlight)
            .accessibilityLabel(
                Text(
                    verbatim: GameSwitcherText.description(
                        name: game.name, state: state, unread: game.unread, attention: game.attention)
                )
            )
            .accessibilityHint(Text(.gameShow))
            .accessibilityAddTraits(isFront ? .isSelected : [])
            .accessibilityFocused(focus, equals: .game(game.name))

            Button(action: close) {
                Label {
                    Text(.gameClose(game.name))
                } icon: {
                    Image(systemName: "xmark.circle")
                }
                .labelStyle(.iconOnly)
                .font(.title3)
            }
            .buttonStyle(.borderless)
        }
        // A trackpad's or mouse's right click, or a long press
        .contextMenu {
            Button(role: .destructive, action: close) {
                Label {
                    Text(.gameClose(game.name))
                } icon: {
                    Image(systemName: "xmark.circle")
                }
            }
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
