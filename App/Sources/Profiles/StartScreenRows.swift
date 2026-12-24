import MudletCore
import SwiftUI
import UIKit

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
            EditOrOpening(name: name, opening: opening, edit: edit)
        }
    }
}

/// The pencil that opens a game's editor, or while its profile loads for a tap here, a wheel in its place: the game's
/// screen comes once it has loaded
struct EditOrOpening: View {
    let name: String
    let opening: Bool
    var edit: (() -> Void)?

    var body: some View {
        if opening {
            ProgressView()
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(Text(.profileOpening(name)))
        } else if let edit {
            EditGameButton(name: name, edit: edit)
        }
    }
}

private struct EditGameButton: View {
    let name: String
    var edit: () -> Void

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

/// For the test to read, on the Mac's own disk, which a simulator's app can write
func keysTrace(_ what: String) {
    let line = "\(Date().timeIntervalSince1970) \(what)\n"
    let file = URL(fileURLWithPath: "/tmp/keys-trace.log")
    if let handle = try? FileHandle(forWritingTo: file) {
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
        try? handle.close()
    } else {
        try? Data(line.utf8).write(to: file)
    }
}

/// What has the keyboard and the focus, twice a second for a while
@MainActor
func keysWatch(_ times: Int = 16) {
    guard times > 0 else { return }
    var responder = "none"
    var focused = "none"
    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
        for window in scene.windows {
            if let view = keysResponder(in: window) { responder = String(describing: type(of: view)) }
        }
        if let item = scene.focusSystem?.focusedItem { focused = String(describing: type(of: item)) }
    }
    var shown: [String] = []
    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
        for window in scene.windows {
            var next = window.rootViewController
            while let one = next {
                shown.append(String(String(describing: type(of: one)).prefix(24)) + (one.isBeingDismissed ? "-" : ""))
                next = one.presentedViewController
            }
            shown.append("|")
        }
    }
    keysTrace("has \(responder.prefix(40)) \(focused.prefix(40)) shows \(shown.joined(separator: " "))")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { keysWatch(times - 1) }
}

@MainActor
private func keysResponder(in view: UIView) -> UIView? {
    if view.isFirstResponder { return view }
    for subview in view.subviews {
        if let found = keysResponder(in: subview) { return found }
    }
    return nil
}

private let keysSwizzled: Void = {
    for (type, old, new) in [
        (
            UIWindow.self as AnyClass, #selector(UIWindow.sendEvent(_:)), #selector(UIWindow.keysSendEvent(_:))
        ),
        (
            UIApplication.self as AnyClass, #selector(UIApplication.sendAction(_:to:from:for:)),
            #selector(UIApplication.keysSendAction(_:to:from:for:))
        ),
    ] {
        if let a = class_getInstanceMethod(type, old), let b = class_getInstanceMethod(type, new) {
            method_exchangeImplementations(a, b)
        }
    }
}()

func keysTouches() { _ = keysSwizzled }

extension UIWindow {
    @objc fileprivate func keysSendEvent(_ event: UIEvent) {
        let touches = event.type == .touches ? Array(event.allTouches ?? []) : []
        for touch in touches where touch.phase != .stationary {
            keysTrace("touch \(touch.phase.rawValue) on \(touch.view.map { String(describing: type(of: $0)) } ?? "none")")
        }
        if event.type == .presses, let presses = (event as? UIPressesEvent)?.allPresses {
            for press in presses { keysTrace("press \(press.phase.rawValue) \(press.key?.keyCode.rawValue ?? -1)") }
        }
        keysSendEvent(event)
        for touch in touches where touch.phase != .stationary {
            let states = (touch.gestureRecognizers ?? []).filter { $0.state != .possible }
                .map { "\(type(of: $0))=\($0.state.rawValue)" }
            keysTrace("  then \(states.joined(separator: " ").prefix(600))")
        }
    }
}

extension UIApplication {
    @objc fileprivate func keysSendAction(_ action: Selector, to target: Any?, from sender: Any?, for event: UIEvent?)
        -> Bool
    {
        keysTrace("action \(action) to \(target.map { String(describing: type(of: $0)) } ?? "none")")
        return keysSendAction(action, to: target, from: sender, for: event)
    }
}
