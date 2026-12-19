import MudletCore
import SwiftUI

/// The game screen: the title with the connection's state, the banner after a drop, the main console's text in its
/// colours, which follows the newest line until the player scrolls back, with Jump to newest, and the input line with
/// its history. VoiceOver says new text as it comes.
struct GameView: View {
    let game: GameSession
    let profile: Profile?

    @State private var input = ""
    @State private var history = HistoryPosition()
    @State private var atBottom = true
    @State private var unseen = 0
    @State private var refusal: String?
    @FocusState private var inputFocused: Bool
    @AccessibilityFocusState private var bannerFocused: Bool
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        VStack(spacing: 0) {
            if let banner = game.banner {
                ConnectionBannerView(name: game.name, banner: banner, focused: $bannerFocused) {
                    game.reconnect(to: profile)
                }
            }
            console
            Divider()
            inputLine
        }
        .navigationTitle(Text(verbatim: game.name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                GameTitle(name: game.name, connection: game.connection)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        game.reconnect(to: profile)
                    } label: {
                        Label {
                            Text(.gameReconnect)
                        } icon: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    Button(role: .destructive) {
                        game.disconnect()
                    } label: {
                        Label {
                            Text(.gameDisconnect)
                        } icon: {
                            Image(systemName: "xmark.circle")
                        }
                    }
                    .disabled(game.connection == .disconnected)
                } label: {
                    Label {
                        Text(.gameMenu)
                    } icon: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .onAppear {
            inputFocused = true
            announceWhileVoiceOverRuns()
        }
        .onChange(of: voiceOver) { announceWhileVoiceOverRuns() }
        // VoiceOver goes to the banner's words, so a player listening to the game hears the connection end, and
        // Reconnect is the next swipe: an announcement alone would be cut off by the game's text that follows
        .onChange(of: game.banner) { _, banner in
            if banner != nil { bannerFocused = true }
        }
        .focusedSceneValue(\.gameScreen, GameScreenActions(game: game, profile: profile))
        .onDisappear { game.announcer = nil }
        .alert(
            Text(.secureOfferTitle),
            isPresented: Binding(get: { game.secureOffered }, set: { _ in })
        ) {
            Button {
                answerSecureOffer(true)
            } label: {
                Text(.secureOfferAccept)
            }
            Button {
                answerSecureOffer(false)
            } label: {
                Text(.secureOfferDecline)
            }
            Button(role: .cancel) {
                // Answers neither: the game asks again with its next offer
            } label: {
                Text(.secureOfferLater)
            }
        } message: {
            Text(.secureOfferText)
        }
        .sheet(
            item: Binding(get: { game.refusedCertificate.map(IdentifiedCertificate.init) }, set: { _ in })
        ) { item in
            CertificateQuestion(
                certificate: item.certificate,
                accept: {
                    do {
                        try game.acceptCertificate(reconnectingTo: profile)
                    } catch {
                        refusal = String(describing: error)
                    }
                },
                cancel: { game.dismissCertificate() })
        }
        .refusalAlert($refusal)
    }

    private var console: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(game.lines) { line in
                        ConsoleLineText(text: line.text.isEmpty ? " " : line.text, runs: line.runs, colors: colors)
                            .id(line.id)
                            .accessibilityIdentifier(AccessibilityIDs.consoleLine)
                            .accessibilityHidden(line.text.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if let tail = game.tailLine {
                        ConsoleLineText(text: tail.text, runs: tail.runs, colors: colors)
                            .id(tail.id)
                            .accessibilityIdentifier(AccessibilityIDs.consoleLine)
                    }
                }
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
            }
            .background(Color(colors.background))
            .defaultScrollAnchor(.bottom)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.containerSize.height >= geometry.contentSize.height - 24
            } action: { _, bottom in
                atBottom = bottom
                if bottom { unseen = 0 }
            }
            .onChange(of: game.lines.count) { old, new in
                if atBottom {
                    scrollToNewest(proxy)
                } else {
                    unseen += max(new - old, 0)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !atBottom {
                    Button {
                        scrollToNewest(proxy)
                        unseen = 0
                    } label: {
                        Label {
                            unseen > 0 ? Text(.gameJumpToNewestCount(unseen)) : Text(.gameJumpToNewest)
                        } icon: {
                            Image(systemName: "arrow.down")
                        }
                    }
                    .buttonStyle(FilledButtonStyle())
                    .padding()
                    .keyboardShortcut(.downArrow, modifiers: .command)
                }
            }
        }
    }

    /// The console's own colours, where a run sets none; the screen around it keeps the system's, as on Android
    private var colors: ConsoleColors {
        ConsoleColors.of(game.statuses["consoleColors"])
    }

    private var inputLine: some View {
        Group {
            if game.hidesInput {
                SecureField(text: $input) { Text(.gameInput) }
            } else {
                TextField(text: $input) { Text(.gameInput) }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    // A held modifier leaves the arrow to the keys it makes, as ⌘↓ for Jump to newest
                    .onKeyPress(.upArrow) { press in
                        guard press.modifiers.isEmpty, history.canGoBack(game.historyLines) else { return .ignored }
                        history = history.back(game.historyLines, typed: input)
                        input = history.shown(game.historyLines)
                        return .handled
                    }
                    .onKeyPress(.downArrow) { press in
                        guard press.modifiers.isEmpty, history.canGoForward else { return .ignored }
                        history = history.forward()
                        input = history.shown(game.historyLines)
                        return .handled
                    }
            }
        }
        .focused($inputFocused)
        .submitLabel(.send)
        .onSubmit(send)
        .padding()
    }

    private func answerSecureOffer(_ accept: Bool) {
        do {
            try game.answerSecureOffer(accept)
        } catch {
            refusal = String(describing: error)
        }
    }

    private func scrollToNewest(_ proxy: ScrollViewProxy) {
        if let last = game.tailLine?.id ?? game.lines.last?.id {
            proxy.scrollTo(last, anchor: .bottom)
        }
    }

    private func announceWhileVoiceOverRuns() {
        game.announcer =
            voiceOver
            ? { text in AccessibilityNotification.Announcement(text).post() }
            : nil
    }

    private func send() {
        if game.hidesInput {
            game.engine.sendHidden(input)
        } else {
            game.engine.send(input)
        }
        input = ""
        history = HistoryPosition()
        inputFocused = true
    }
}

/// The game screen's title: the game's name, and the connection's state in a few words under it, read as one.
struct GameTitle: View {
    let name: String
    let connection: Connection

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: name)
                .font(.headline)
            state
                .font(.caption)
        }
        // A bar's height is fixed: past this size the two lines would be cut off, so the title stays at it, as
        // UIKit's bar titles do, and a long press shows it large
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityShowsLargeContentViewer()
    }

    private var state: Text {
        switch connection {
        case .connecting: Text(.gameConnecting)
        case .connected: Text(.gameConnected)
        case .disconnected: Text(.gameDisconnected)
        case .error: Text(.gameConnectionError)
        }
    }
}

/// The banner under the title after the connection ended without the player's Disconnect, with Reconnect or Try
/// again.
struct ConnectionBannerView: View {
    let name: String
    let banner: ConnectionBanner
    let focused: AccessibilityFocusState<Bool>.Binding
    let retry: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                message
                Spacer()
                button
            }
            VStack(alignment: .leading, spacing: 8) {
                message
                button
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
    }

    @ViewBuilder private var message: some View {
        Group {
            switch banner {
            case .dropped:
                Text(.gameBannerDropped(name))
            case .failedToConnect:
                Text(.gameBannerFailed(name))
            case .error(let reason):
                Text(.gameBannerError(name, reason))
            }
        }
        .accessibilityFocused(focused)
    }

    private var button: some View {
        Button(action: retry) {
            banner == .dropped ? Text(.gameReconnect) : Text(.gameTryAgain)
        }
        .buttonStyle(FilledButtonStyle())
    }
}

/// A button filled with the accent, its label dark on the dark appearance's light sandstone and white on the light
/// one's dark sandstone: `.borderedProminent` keeps the label white on both, too faint on the light fill.
// SwiftUI's: MudletCore has a ButtonStyle of its own, for the scripts' button bars
struct FilledButtonStyle: SwiftUI.ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.accentColor, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}
