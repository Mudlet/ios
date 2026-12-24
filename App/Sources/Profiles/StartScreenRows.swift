import MudletCore
import SwiftUI

/// The game to go on with, large, as Android's start screen has it: its state and badges while it is open, with Close,
/// and Reconnect once nothing dials for it; else "Last played", if it is. Its logo is that of the game Mudlet lists
/// that it is, if it is one.
struct LargeGame: View {
    let name: String
    /// Its run, while it is open
    let game: OpenGame?
    /// Its connection as its banner shows it (`AppEngine.connectionState(of:)`), while it is open
    let state: ConnectionState?
    let lastPlayed: Bool
    /// Whether it is opening: its screen comes once its profile has loaded
    let opening: Bool
    let isFront: Bool
    let listed: ListedGame?
    var play: () -> Void
    /// nil while it is connected, or on the way to it, or not open
    var reconnect: (() -> Void)?
    var edit: (() -> Void)?
    var close: () -> Void
    var focus: AccessibilityFocusState<OpenGameFocus?>.Binding

    @Environment(\.dynamicTypeSize) private var typeSize

    /// What is over the name: the name's label says it to VoiceOver
    private var over: String? {
        state?.words ?? (lastPlayed ? String(localized: .startLastPlayed) : nil)
    }

    private var label: String {
        if let game, let state {
            return GameSwitcherText.description(
                name: name, state: state.words, unread: game.unread, attention: game.attention)
        }
        return over.map { String(localized: .gameState(name, $0)) } ?? name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // At the accessibility sizes a word of the state's needs the row's width
            let layout =
                typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                HStack(spacing: 8) {
                    if let over {
                        // In the primary colour: the secondary grey falls just short of the contrast asked
                        Text(verbatim: over)
                            .font(.subheadline)
                            .accessibilityHidden(true)
                    }
                    if let game { GameBadges(unread: game.unread, attention: game.attention) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) {
                    EditOrOpening(name: name, opening: opening, edit: edit)
                    if game != nil {
                        Button(action: close) {
                            Label {
                                Text(.gameClose(name))
                            } icon: {
                                Image(systemName: "xmark.circle")
                            }
                            .labelStyle(.iconTarget)
                            .font(.title3)
                        }
                        .buttonStyle(.borderless)
                        .hoverEffect(.highlight)
                        .help(Text(.gameClose(name)))
                    }
                }
            }
            if let listed { GameLogo(game: listed, height: 48, alignment: .leading) }
            Text(verbatim: name)
                .font(.title.bold())
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(Text(verbatim: label))
                .accessibilityAddTraits(isFront ? [.isHeader, .isSelected] : .isHeader)
                // Before the buttons over it
                .accessibilitySortPriority(1)
                .accessibilityFocused(focus, equals: .large)
            Button(action: play) {
                Label {
                    Text(.startPlay)
                } icon: {
                    Image(systemName: "play.fill")
                }
                .labelStyle(.row)
                .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(ReachedByKeys())
            .buttonStyle(FilledButtonStyle())
            .contentShape(.hoverEffect, Capsule())
            .hoverEffect(.highlight)
            .accessibilityLabel(Text(.startPlayGame(name)))
            // Play goes to the game as it is, which may be open offline, or disconnected and only to be read
            if let reconnect {
                // As its banner says it
                let retries = state?.mudletRetries == true
                Button(action: reconnect) {
                    Text(retries ? LocalizedStringResource.gameReconnectNow : .gameReconnect)
                        .bold()
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(ReachedByKeys())
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .hoverEffect(.highlight)
                .accessibilityLabel(
                    Text(retries ? LocalizedStringResource.gameReconnectNowTo(name) : .gameReconnectTo(name)))
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .closesOnDelete(game == nil ? nil : close)
    }
}

/// One of the player's games that is neither open nor the large one, in a short row: a tap plays it.
struct OtherGameRow: View {
    let name: String
    let opening: Bool
    var play: () -> Void
    var edit: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // As an open game's row (`OpenGameRow`): the name has the row's width at the accessibility sizes
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        layout {
            Button(action: play) {
                HStack(spacing: 12) {
                    if !large {
                        Image(systemName: "play.fill")
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: name)
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .rowButtonLabel()
            }
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8))
            .hoverEffect(.highlight)
            .accessibilityLabel(Text(.startPlayGame(name)))
            EditOrOpening(name: name, opening: opening, edit: edit, end: RowEnd(under: large))
        }
    }
}

/// The pencil that opens a game's editor, or while its profile loads for a tap here, a wheel in its place: the game's
/// screen comes once it has loaded
struct EditOrOpening: View {
    let name: String
    let opening: Bool
    var edit: (() -> Void)?
    /// In a row whose main button is its row's
    var end: RowEnd?

    var body: some View {
        if opening {
            ProgressView()
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(Text(.profileOpening(name)))
        } else if let edit {
            EditGameButton(name: name, edit: edit, end: end)
        }
    }
}

private struct EditGameButton: View {
    let name: String
    var edit: () -> Void
    let end: RowEnd?

    var body: some View {
        Button(action: edit) {
            Label {
                Text(.profileEditLabel(name))
            } icon: {
                Image(systemName: "pencil")
            }
            .labelStyle(.iconTarget)
        }
        .buttonStyle(.borderless)
        .hoverEffect(.highlight)
        .rowEndTarget(end, action: edit)
        .help(Text(.profileEditLabel(name)))
    }
}

/// "Find a game", which goes to the `count` games Mudlet offers
struct FindGameRow: View {
    let count: Int
    var find: () -> Void

    var body: some View {
        Button(action: find) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(.startFind)
                        .font(.headline)
                    Text(.startFindCount(count))
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.footnote.bold())
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .rowButtonLabel()
        }
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8))
        .hoverEffect(.highlight)
    }
}

extension View {
    /// The label of the button that is its row's main one, in the list's own style. iPadOS lets a hardware keyboard's
    /// arrows reach a row only by such a button, unless Full Keyboard Access is on; any other in the row has a style of
    /// its own, or a tap on the row is one on each. The style would tint the words
    func rowButtonLabel() -> some View {
        foregroundStyle(Color.primary)
            .contentShape(Rectangle())
    }

    /// For a small button at the end of a row whose main one is its row's (`rowButtonLabel`), which would take the taps
    /// just beside this one: the row's end does what the button does. It looks and lies as without, and VoiceOver finds
    /// the button alone
    func rowEndTarget(_ end: RowEnd?, action: @escaping () -> Void) -> some View {
        background {
            if let end {
                // Not a target of the button's own past its frame, where a button in a list takes no taps
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(perform: action)
                    .accessibilityHidden(true)
                    .padding(end.room)
            }
        }
    }
}

/// Where a small button is at the end of its row (`rowEndTarget`): `last` with no other after it, and `under` the row's
/// main button rather than beside it, as at the accessibility sizes
struct RowEnd {
    var last = true
    var under = false

    /// Out from the button: beside the main one, on to the edges of the row's cell, which no tap goes past, and under
    /// it a little, as the rest of that line is the row's, blank or not
    fileprivate var room: EdgeInsets {
        let edge: CGFloat = under ? -8 : -1000
        // Two of them, 12 apart at most, meet between
        return EdgeInsets(top: under ? -4 : edge, leading: -8, bottom: edge, trailing: last ? edge : -4)
    }
}

/// Keeps a tap on a small button at the end of a row from being one on the row too, in a list with a search. On an
/// iPad the tap that ends a search with nothing typed runs the small button's action and then, some 5 to 25 ms later,
/// that of the row's main button (`rowButtonLabel`), as the list still takes the tap for the whole cell's
@MainActor
final class RowTaps {
    /// Until it ends, a small button has the tap
    private var taken: Task<Void, Never>?

    /// Runs what the small button does, or the row's end beside it (`rowEndTarget`)
    func onEnd(_ action: () -> Void) {
        action()
        taken?.cancel()
        // Well after the row's action, and before a second tap's. Slept rather than read off a clock, as a main thread
        // held up, by the sheet the button opens say, holds up this as well as the row's action, which waits before it
        taken = Task {
            try? await Task.sleep(for: .milliseconds(300))
            // Asked for here, as another tap may come once the sleep is over
            if !Task.isCancelled { taken = nil }
        }
    }

    /// Runs what a row does, unless its tap was a small button's: that of any row, as the eye's own row goes from under
    /// the tap and another takes its place
    func onRow(_ action: () -> Void) {
        if taken == nil { action() }
    }
}

/// Lets a hardware keyboard's arrows reach a button that is not its row's main one (`rowButtonLabel`), as where a tap
/// beside it is to do nothing; Return then presses it. The style given after it draws the button
struct ReachedByKeys: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Reached(configuration: configuration)
    }

    private struct Reached: View {
        let configuration: Configuration

        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Button(role: configuration.role, action: configuration.trigger) { configuration.label }
                // With a hardware keyboard alone, as a script's label (`LabelClick`), but not for `.activate` alone:
                // only Full Keyboard Access reaches that
                .focusable(PadConditions.shared.hardwareKeyboard && isEnabled)
        }
    }
}

/// A row's icon and words side by side. The system's own style in a list cuts the words at the larger text sizes, as the
/// accessibility audit has it, where these wrap. SwiftUI is named, as MudletCore has a `LabelStyle` too
struct RowLabelStyle: SwiftUI.LabelStyle {
    @ScaledMetric private var iconWidth: CGFloat = 26

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon
                .frame(minWidth: iconWidth)
                .accessibilityHidden(true)
            configuration.title
        }
    }
}

extension SwiftUI.LabelStyle where Self == RowLabelStyle {
    static var row: RowLabelStyle { RowLabelStyle() }
}

/// A way to a game that is not a tap on one, a row under the player's games. A new one goes here
enum StartWay: Hashable {
    case add, importProfile
    /// Mudlet on the player's PC
    case remote
    /// The developers' screen, as on Android's in a debug build
    case selfTest

    /// Those a player with no games yet has over Mudlet's too
    static let first: [StartWay] = [.add, .importProfile]
    static let more: [StartWay] = {
        var ways: [StartWay] = []
        #if REMOTE_PLAY
            ways.append(.remote)
        #endif
        #if DEBUG
            ways.append(.selfTest)
        #endif
        return ways
    }()
}

/// What a player with no games yet reads over Mudlet's, with the ways to a game that is not among them, side by side
/// where they fit so that the first games are in view
struct StartWelcome<Ways: View>: View {
    @ViewBuilder var ways: Ways

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(.startWelcomeTitle)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(.startWelcomeText)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { ways }
                    .fixedSize()
                VStack(alignment: .leading, spacing: 8) { ways }
            }
            .buttonStyle(ReachedByKeys())
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .labelStyle(.titleOnly)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
