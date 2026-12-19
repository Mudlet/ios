import MudletCore
import SwiftUI
import UIKit
import os

extension ListedGame: TelnetLinkGame {}

extension View {
    /// What the app does with what other apps open with it (`ProfileTransfers.opened`): a `telnet://` or `telnets://`
    /// link (the game link prompt) and a `.zip` of a profile (the import sheet), shown with the list's Import's sheet
    /// in a window of the transfers' own (`TransferWindow`). `open` shows a game once it is connected, in whichever
    /// layout the app has.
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

/// What a file or link another app opened raises, and the list's Import's sheet, show in a window over the scene's:
/// while a sheet, cover or alert is up in the scene's window, a screen under it can present nothing, and SwiftUI drops
/// what it tries. Shown only while it has something up, as it takes every touch.
@MainActor
final class TransferWindow {
    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "Transfers")

    private let transfers: ProfileTransfers
    private let window: UIWindow
    private weak var sceneWindow: UIWindow?
    /// The newest check, which alone acts: what was presented changed since an earlier one began
    private var checks = 0

    init?(transfers: ProfileTransfers, over sceneWindow: UIWindow) {
        guard let windowScene = sceneWindow.windowScene else {
            Self.log.error("No scene for the transfers' window yet")
            return nil
        }
        self.transfers = transfers
        self.sceneWindow = sceneWindow
        window = PassThroughWindow(windowScene: windowScene)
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
            checks += 1
            let check = checks
            Task { @MainActor [weak self] in
                // SwiftUI drops a presentation UIKit refuses, as one made while another is dismissed, which would
                // leave the window up over the app with nothing on it: made afresh once, then dropped
                for retry in [true, false] {
                    try? await Task.sleep(for: .seconds(2))
                    guard let self, check == checks, transfers.presenting, !window.isHidden,
                        window.rootViewController?.presentedViewController == nil
                    else { return }
                    if retry {
                        Self.log.notice("The transfers' window had nothing up; presenting it again")
                        transfers.hold(Set(Held.allCases))
                    }
                }
                guard let self else { return }
                Self.log.error("The transfers' window had nothing up; dropped what it held")
                window.isHidden = true
                sceneWindow?.makeKey()
                transfers.dropUnshown()
            }
        } else if !window.isHidden {
            Task { @MainActor [weak self] in
                // After SwiftUI's dismissal, which a hidden window would leave half done
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !transfers.presenting else { return }
                window.isHidden = true
                sceneWindow?.makeKey()
            }
        }
    }
}

/// Lets a touch outside what the transfers' window presents through to the scene's, so a presentation SwiftUI
/// dropped leaves the app usable
private final class PassThroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === rootViewController?.view ? nil : hit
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
        let front = isHost(transfers.hosts.last) && !transfers.holding.contains(.alert)
        let alert = front ? transfers.alert : nil
        content
            .onAppear { transfers.hostAppeared(id) }
            .onDisappear { transfers.hostGone(id) }
            .profileImportSheet(
                transfers, shown: isHost(transfers.importHost) && !transfers.holding.contains(.importSheet)
            )
            .alert(
                title(alert),
                isPresented: Binding(get: { alert != nil }, set: { if !$0 { transfers.alert = nil } }),
                presenting: alert
            ) { shown in
                if case .question(let question) = shown {
                    Button {
                        // Once the question is gone, so a refusal it meets shows in its place
                        Task {
                            try? await Task.sleep(for: .milliseconds(500))
                            transfers.connectLink(question)
                        }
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
                case .notAnAddress: Text(.gameLinkRefusedText)
                case .fileWhileImporting: Text(.profileFileBusy)
                case .dropWhileImporting: Text(.profileDropBusy)
                case .refused(let why): Text(verbatim: why)
                }
            }
            .sheet(
                item: Binding(
                    get: {
                        isHost(transfers.linkDraftHost) && !transfers.holding.contains(.linkDraft)
                            ? transfers.linkDraft : nil
                    },
                    set: {
                        // Not the editor a hold closes, to show a newer link's
                        if $0 == nil && !transfers.holding.contains(.linkDraft) { transfers.linkDraftClosed() }
                    })
            ) { draft in
                ProfileEditor(engine: transfers.engine, profile: nil, draft: draft.profile)
                    .transferHost()
                    .environment(transfers)
            }
    }

    /// Whether this is the screen of that id; with none, the window's own
    private func isHost(_ host: UUID?) -> Bool {
        host.map { $0 == id } ?? root
    }

    private func title(_ alert: TransferAlert?) -> Text {
        switch alert {
        case .question, nil: Text(.gameLinkTitle)
        case .notAnAddress: Text(.gameLinkRefusedTitle)
        case .fileWhileImporting, .dropWhileImporting: Text(.profileFileTitle)
        case .refused: Text(.refusalTitle)
        }
    }
}
