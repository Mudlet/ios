import MudletCore
import SwiftUI

/// An open game, in the switcher and on the start screen: its name, state and badges, which brings it to the front,
/// marked while it is; then its edit button, on the start screen, and its close button
struct OpenGameRow: View {
    let game: OpenGame
    /// Its connection as its banner shows it (`AppEngine.connectionState(of:)`)
    let state: ConnectionState
    let isFront: Bool
    var bringToFront: () -> Void
    var close: () -> Void
    /// Opens its editor; nil in the switcher, which has none
    var edit: (() -> Void)?
    /// Whether a tap on the start screen is opening it: its screen comes once its profile has loaded
    var opening = false
    var focus: AccessibilityFocusState<OpenGameFocus?>.Binding
    /// The start screen's arrow-key focus; nil in the switcher, which has none
    var keyFocus: FocusState<ListRow?>.Binding?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let words = state.words
        // At the accessibility sizes the badges and the buttons go under the name, which then has the row's width: beside
        // them its words break in three
        let large = dynamicTypeSize.isAccessibilitySize
        let layout =
            large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button(action: bringToFront) {
                HStack(spacing: 12) {
                    // Its room is kept so that the names line up, where there is room to keep
                    if isFront || !large {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                            .opacity(isFront ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    layout {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: game.name)
                                .font(.body)
                            // In the primary colour: the secondary grey falls just short of the contrast asked
                            Text(verbatim: words)
                                .font(.footnote)
                                .foregroundStyle(Color.primary)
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
                        name: game.name, state: words, unread: game.unread, attention: game.attention)
                )
            )
            .accessibilityHint(Text(.gameShow))
            .accessibilityAddTraits(isFront ? .isSelected : [])
            .accessibilityFocused(focus, equals: .game(game.name))
            .keyFocused(keyFocus, equals: .open(game.name))

            HStack(spacing: 12) {
                EditOrOpening(name: game.name, opening: opening, edit: edit)
                Button(action: close) {
                    Label {
                        Text(.gameClose(game.name))
                    } icon: {
                        Image(systemName: "xmark.circle")
                    }
                    .labelStyle(.iconTarget)
                    .font(.title3)
                }
                .buttonStyle(.borderless)
            }
        }
        // A trackpad's or mouse's right click, or a long press
        .contextMenu {
            if let edit {
                Button(action: edit) {
                    Label {
                        Text(.profileEditLabel(game.name))
                    } icon: {
                        Image(systemName: "pencil")
                    }
                }
            }
            Button(role: .destructive, action: close) {
                Label {
                    Text(.gameClose(game.name))
                } icon: {
                    Image(systemName: "xmark.circle")
                }
            }
        }
    }

    /// Asks first, through `closing`, while closing would end a connection, one on its way, or Mudlet's reconnecting
    /// and retrying (`ConnectionState.live`); else closes it
    static func close(
        _ name: String, live: Bool, asking closing: Binding<String?>, now closeNow: (String) -> Void
    ) {
        if live {
            closing.wrappedValue = name
        } else {
            closeNow(name)
        }
    }

    /// The game whose row takes the focus once `name`'s closes: the one after it, else the one before, else none
    static func focusAfterClosing(_ name: String, in names: [String]) -> String? {
        guard let index = names.firstIndex(of: name) else { return nil }
        if names.indices.contains(index + 1) { return names[index + 1] }
        return index > 0 ? names[index - 1] : nil
    }

    /// Says it at once, over what VoiceOver is reading
    static func announce(_ text: String) {
        var announcement = AttributedString(text)
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
    }
}

/// Where VoiceOver's focus goes once an open game closes
enum OpenGameFocus: Hashable {
    case game(String)
    /// The game the start screen shows large
    case large
    /// The switcher's Open another game
    case openAnother
}

extension View {
    @ViewBuilder fileprivate func keyFocused(_ binding: FocusState<ListRow?>.Binding?, equals row: ListRow) -> some View
    {
        if let binding {
            focused(binding, equals: row)
        } else {
            self
        }
    }
}
