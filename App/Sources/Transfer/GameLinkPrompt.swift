import MudletCore
import SwiftUI
import UIKit

extension ListedGame: TelnetLinkGame {}

extension View {
    /// What the app does with what other apps open with it (`ProfileTransfers.opened`): a `telnet://` or `telnets://`
    /// link (the game link prompt) and a `.zip` of a profile (the import sheet), shown in a window of the transfers'
    /// own (`TransferWindow`). `open` shows a game once it is connected, in whichever layout the app has.
    func profileTransfers(_ transfers: ProfileTransfers, games: [ListedGame], open: @escaping (String) -> Void)
        -> some View
    {
        modifier(ProfileTransfersModifier(transfers: transfers, games: games, open: open))
    }

    /// Makes this screen of the transfers' window one that presents its questions and sheets while it is the one in
    /// front, as a screen a sheet covers can present nothing; a sheet stays over the screen it was raised on until
    /// that one goes. root: the window's own screen, which presents what was raised before any screen appeared.
    func transferHost(root: Bool = false) -> some View {
        modifier(TransferHost(root: root))
    }
}

private struct ProfileTransfersModifier: ViewModifier {
    let transfers: ProfileTransfers
    let games: [ListedGame]
    let open: (String) -> Void

    @State private var window: TransferWindow?

    func body(content: Content) -> some View {
        content
            .environment(transfers)
            .onOpenURL { transfers.opened($0, games: games) }
            .onAppear { transfers.show = open }
            .background {
                WindowReader { found in
                    // Not while SwiftUI updates the view the reader is in
                    Task { if window == nil { window = TransferWindow(transfers: transfers, over: found) } }
                }
            }
    }
}

/// What other apps open with Mudlet shows in a window over the scene's: a sheet, cover or alert already up there,
/// from any screen, would cover what the app's own screens presented, which SwiftUI then drops. The window is shown
/// only while it has something to present, as it takes every touch.
@MainActor
final class TransferWindow {
    private let transfers: ProfileTransfers
    private let window: UIWindow
    private weak var scene: UIWindow?

    init?(transfers: ProfileTransfers, over scene: UIWindow) {
        guard let windowScene = scene.windowScene else { return nil }
        self.transfers = transfers
        self.scene = scene
        window = UIWindow(windowScene: windowScene)
        // Over the scene's window and all it presents; the system's own alerts stay above
        window.windowLevel = .normal + 1
        window.backgroundColor = .clear
        let host = UIHostingController(
            rootView: Color.clear.ignoresSafeArea().transferHost(root: true).environment(transfers))
        host.view.backgroundColor = .clear
        window.rootViewController = host
        follow()
    }

    private func follow() {
        let presenting = withObservationTracking {
            transfers.presenting
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.follow() }
        }
        if presenting {
            if window.isHidden { window.makeKeyAndVisible() }
        } else if !window.isHidden {
            Task { @MainActor [weak self] in
                // After SwiftUI's dismissal, which a hidden window would leave half done
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !transfers.presenting else { return }
                window.isHidden = true
                scene?.makeKey()
            }
        }
    }
}

/// Finds the window the scene's views are in
private struct WindowReader: UIViewRepresentable {
    let found: @MainActor (UIWindow) -> Void

    func makeUIView(context: Context) -> ReaderView {
        ReaderView(found: found)
    }

    func updateUIView(_ view: ReaderView, context: Context) {}

    final class ReaderView: UIView {
        let found: @MainActor (UIWindow) -> Void

        init(found: @escaping @MainActor (UIWindow) -> Void) {
            self.found = found
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { found(window) }
        }
    }
}

private struct TransferHost: ViewModifier {
    let root: Bool

    @Environment(ProfileTransfers.self) private var transfers
    @State private var id = UUID()

    func body(content: Content) -> some View {
        let front = transfers.hosts.last.map { $0 == id } ?? root
        let alert = front ? transfers.alert : nil
        content
            .onAppear { transfers.hostAppeared(id) }
            .onDisappear { transfers.hostGone(id) }
            .profileImportSheet(transfers, shown: transfers.importHost.map { $0 == id } ?? root)
            .alert(
                title(alert),
                isPresented: Binding(get: { alert != nil }, set: { if !$0 { transfers.alert = nil } }),
                presenting: alert
            ) { shown in
                if case .question(let question) = shown {
                    Button {
                        // Once the question is gone, so a refusal it meets shows in its place
                        Task { transfers.connectLink(question) }
                    } label: {
                        Text(.gameLinkConnect)
                    }
                    .keyboardShortcut(.defaultAction)
                    Button(role: .cancel) {
                    } label: {
                        Text(.cancel)
                    }
                } else {
                    Button(role: .cancel) {
                    } label: {
                        Text(.ok)
                    }
                }
            } message: { shown in
                switch shown {
                case .question(let question):
                    switch question.target {
                    case .profile(let name): Text(.gameLinkQuestionProfile(question.link.address, name))
                    case .game(let game): Text(.gameLinkQuestionGame(question.link.address, game.name))
                    }
                case .linkRefused: Text(.gameLinkRefusedText)
                case .fileWhileImporting: Text(.profileFileBusy)
                case .refused(let why): Text(verbatim: why)
                }
            }
            .sheet(
                item: Binding(
                    get: { (transfers.linkDraftHost.map { $0 == id } ?? root) ? transfers.linkDraft : nil },
                    set: { if $0 == nil { transfers.linkDraftClosed() } })
            ) { draft in
                ProfileEditor(engine: transfers.engine, profile: nil, draft: draft.profile)
                    .transferHost()
                    .environment(transfers)
            }
    }

    private func title(_ alert: TransferAlert?) -> Text {
        switch alert {
        case .question, nil: Text(.gameLinkTitle)
        case .linkRefused: Text(.gameLinkRefusedTitle)
        case .fileWhileImporting: Text(.profileFileTitle)
        case .refused: Text(.refusalTitle)
        }
    }
}
