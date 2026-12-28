import MudletCore
import SwiftUI

/// Playing through Mudlet on the player's PC, as Android's RemoteScreen: the pairing until this device has one, then
/// the game on the PC, its text and the input line, connected while the screen shows and the app is not in the
/// background. The PC keeps the game going meanwhile.
struct RemotePlayView: View {
    let remote: RemoteGame

    @State private var screen = UUID()
    @State private var shown = false
    @State private var forgetting = false
    @State private var refusal: String?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // A Group would give what follows to each branch, and the pairing form's going, once paired, would stop the game
        ZStack {
            if let game = remote.game {
                RemoteGameView(remote: remote, game: game)
            } else {
                RemotePairingForm(remote: remote) { forgetting = true }
            }
        }
        .navigationTitle(Text(.remoteTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if remote.play.pairing != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        forgetting = true
                    } label: {
                        Label {
                            Text(.remoteForget)
                        } icon: {
                            Image(systemName: "trash")
                        }
                    }
                }
            }
        }
        .confirmationDialog(Text(.remoteForgetQuestion), isPresented: $forgetting, titleVisibility: .visible) {
            Button(role: .destructive) {
                if !remote.forget() { refusal = String(localized: .remoteForgetFailed) }
            } label: {
                Text(.remoteForget)
            }
        } message: {
            Text(.remoteForgetText)
        }
        .refusalAlert($refusal)
        .onAppear {
            shown = true
            follow(scenePhase)
        }
        .onDisappear {
            shown = false
            remote.stop(for: screen)
        }
        .onChange(of: scenePhase) { _, phase in follow(phase) }
    }

    private func follow(_ phase: ScenePhase) {
        guard shown else { return }
        if phase == .background { remote.stop(for: screen) } else { remote.start(for: screen) }
    }
}

/// Where the player scans or pastes the link of desktop Mudlet's "Play from your phone".
private struct RemotePairingForm: View {
    let remote: RemoteGame
    let forget: () -> Void

    // Never stored: the link holds the pairing's secret
    @State private var link = ""
    @State private var problem: String?
    @State private var scanning = false
    @State private var scanned: String?

    var body: some View {
        Form {
            switch remote.play.unread {
            case .keychain:
                Section {
                    Text(.remoteUnreadKeychain)
                    Button {
                        remote.read()
                        // Nothing changes on the screen where it fails again
                        if remote.play.unread != nil {
                            GameSession.post(String(localized: .remoteUnreadKeychain), assertive: true)
                        }
                    } label: {
                        Text(.gameTryAgain)
                    }
                }
            case .unusable:
                Section {
                    Text(.remoteUnreadUnusable)
                    Button(role: .destructive, action: forget) {
                        Text(.remoteForget)
                    }
                }
            case nil: EmptyView()
            }
            Section {
                Button {
                    scanning = true
                } label: {
                    Text(.remoteScan)
                }
                TextField(text: $link, axis: .vertical) {
                    Text(.remotePairLink)
                }
                .accessibilityLabel(Text(.remotePairLink))
                .lineLimit(1...4)
                .frame(minHeight: 44)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: link) { problem = nil }
                // iOS does not say which thread it calls back on
                PasteButton(payloadType: String.self) { @Sendable texts in
                    Task { @MainActor in link = texts.first ?? link }
                }
                Button {
                    pair(with: link)
                } label: {
                    Text(.remotePair)
                }
                .disabled(link.allSatisfy(\.isWhitespace))
            } header: {
                Text(.remotePairHeading)
                    .sectionHeading()
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if let problem {
                        Text(verbatim: problem)
                    }
                    Text(.remotePairIntro)
                    Text(.remotePairWarning)
                }
                .sectionFooter()
            }
        }
        .staysForAGame(unsent: !link.isEmpty)
        // Paired once the camera has gone: the game takes this form's place, and the camera with it
        .fullScreenCover(isPresented: $scanning, onDismiss: pairWithScanned) {
            PairingScannerView(camera: DeviceCamera()) {
                scanned = $0
                scanning = false
            }
        }
    }

    private func pairWithScanned() {
        guard let link = scanned else { return }
        scanned = nil
        pair(with: link)
    }

    private func pair(with link: String) {
        problem = remote.pair(link: link)
        if let problem { GameSession.post(problem, assertive: true) }
    }
}

/// The game there: how the channel and the game's own connection stand, its text, and the input line.
private struct RemoteGameView: View {
    let remote: RemoteGame
    let game: GameSession

    @State private var place = ConsolePlace()
    @State private var atBottom = true
    @State private var jumpRequests = 0
    // ⌘C on the input line, while lines of the console are selected
    @State private var copyRequests = 0
    @State private var screen = UUID()
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            RemoteStatusView(remote: remote, game: game)
            ConsoleView(
                game: game, place: place, atBottom: $atBottom, jumpRequests: jumpRequests,
                lineActions: ConsoleLineActions(copySelection: { copyRequests += 1 })
            )
            // Not of a game this device's engine opens
            .environment(\.startSizes, nil)
            .overlay(alignment: .top) {
                if place.selection != nil {
                    LineSelectionBar(game: game, place: place, copyRequests: copyRequests)
                }
            }
            Divider()
            RemoteInputLine(
                remote: remote, game: game, onJumpToNewest: atBottom ? nil : { jumpRequests += 1 },
                onCopyConsole: place.selection == nil ? nil : { copyRequests += 1 },
                escapeTaken: { place.selection != nil }
            )
            .padding(.horizontal)
            // A line of its own for each game in front there: what was not sent, a password among it, is not to stay for
            // the next Send to give to another game
            .id(game.gamesInFront)
        }
        // Else a selection of the line being written would go on to the next line, which takes its number
        .onChange(of: game.clears) { place.selection = nil }
        .onAppear(perform: announceNews)
        .onDisappear { game.setAnnouncer(nil, screen: screen) }
        .onChange(of: voiceOver) { announceNews() }
        .onChange(of: scenePhase) { announceNews() }
    }

    /// VoiceOver says the game's new text, but not the lines missed while away, which may be thousands
    /// (`GameSession.bringsNews`)
    private func announceNews() {
        game.setAnnouncer(
            voiceOver && scenePhase != .background
                ? { AccessibilityNotification.Announcement($0).post() } : nil,
            screen: screen)
    }
}

/// The input line there. Without suggestions or the pad, as on Android: they are kept by the game's name, which here is
/// whichever is in front there.
private struct RemoteInputLine: View {
    let remote: RemoteGame
    let game: GameSession
    let onJumpToNewest: (() -> Void)?
    let onCopyConsole: (() -> Void)?
    let escapeTaken: () -> Bool

    @State private var typed = TypedLine()
    @State private var request: InputLine.Request?

    var body: some View {
        InputLine(
            typed: typed,
            hiddenInput: game.hidesInput,
            history: remote.history,
            request: request,
            onRequestDone: { request = nil },
            onSend: { remote.send($0) },
            onSendHidden: { remote.sendHidden($0) },
            onDismissHidden: { remote.dismissHidden() },
            // Mudlet there completes nothing for a phone
            onComplete: { _ in "" },
            clearAfterSend: game.settings.value(AppSetting.clearInputAfterSend),
            highlightHistory: game.settings.value(AppSetting.highlightHistory),
            onJumpToNewest: onJumpToNewest,
            onCopyConsole: onCopyConsole,
            escapeTaken: escapeTaken
        )
        .staysForAGame(unsent: typed.unsent)
        // The console's selected lines, put on the command line
        // At first too: another game may come to the front there, which makes this again, before it is taken
        .onChange(of: game.commandLineRequest, initial: true) { _, line in
            guard let line else { return }
            game.commandLineRequest = nil
            request = .commandLine(line)
        }
    }
}

/// How the channel to the PC stands and, once it is open, how the game's own connection there does, with the one thing
/// to do about it.
private struct RemoteStatusView: View {
    let remote: RemoteGame
    let game: GameSession

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width

    private var stacked: Bool { width == .compact || typeSize.isAccessibilitySize }

    var body: some View {
        // By the width and the text size and not by what fits, as two layouts would each have a button of its own, and VoiceOver's
        // cursor would go with the one the next words do not fit
        let layout =
            stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            // All its lines, scrolled where the console leaves them no room
            ViewThatFits(in: .vertical) {
                words
                ScrollView { words }
            }
            .layoutPriority(1)
            // Whole beside the words, which take all the width left
            button.fixedSize(horizontal: !stacked, vertical: true)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .onChange(of: said) { GameSession.post(said, assertive: false) }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: channel)
            if let gameThere { Text(verbatim: gameThere) }
            if let problem = remote.problem { Text(verbatim: problem) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    /// What VoiceOver is told as it changes; a problem is told as it comes
    private var said: String { [channel, gameThere].compactMap { $0 }.joined(separator: "\n") }

    private var channel: String {
        switch remote.play.state {
        case .attached: String(localized: .remoteConnected)
        case .connecting(after: let failure?): failure.words
        case .connecting(after: nil), .stopped: String(localized: .remoteConnecting)
        }
    }

    private var gameThere: String? {
        remote.profileOpen.map {
            $0
                ? String(localized: .remoteGameState(remote.gameInFront ?? "", game.connectionState.words))
                : String(localized: .remoteNoProfile)
        }
    }

    @ViewBuilder private var button: some View {
        if remote.play.state != .attached {
            // Through each attempt too, so VoiceOver's cursor stays on it
            if remote.play.hasFailed {
                Button {
                    remote.play.retry()
                } label: {
                    Text(.gameTryAgain)
                }
                .buttonStyle(FilledButtonStyle())
            }
        } else if remote.profileOpen == true {
            // Not by the state's words: an error is told of an attempt that failed, and of what changed nothing too
            if game.online {
                Button {
                    remote.disconnect()
                } label: {
                    Text(.remoteGameDisconnect)
                }
                .buttonStyle(.bordered)
            } else {
                Button {
                    remote.connect()
                } label: {
                    Text(.remoteGameConnect)
                }
                .buttonStyle(FilledButtonStyle())
            }
        }
    }
}
