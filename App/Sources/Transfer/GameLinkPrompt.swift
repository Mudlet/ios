import MudletCore
import SwiftUI
import UIKit
import os

extension ListedGame: TelnetLinkGame {}

extension View {
    /// What the app does with what other apps open with it (`ProfileTransfers.opened`): a `telnet://` or `telnets://`
    /// link (the game link prompt) and a `.zip` of a profile (the import sheet), shown with the list's Import's sheet
    /// in a window of the transfers' own (`OverlayWindow`). `open` shows a game once it is connected, in whichever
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

    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "Transfers")

    func body(content: Content) -> some View {
        content
            .environment(transfers)
            .onOpenURL { url in
                transfers.engine.control.whenFree("opened \(url)") { transfers.opened(url, games: games) }
            }
            .onAppear { transfers.show = open }
            // What a file or link another app opened raises, and the list's Import's sheet, show in a window over the
            // scene's, as a sheet, cover or alert up in the scene's window would cover them
            .overlayWindow { [transfers] found in
                OverlayWindow(
                    over: found, level: OverlayWindow.underAMapFile, log: Self.log,
                    root: Color.clear.ignoresSafeArea().transferHost(root: true).environment(transfers),
                    presenting: { transfers.presenting },
                    unshown: { last in
                        if last { transfers.dropUnshown() } else { transfers.hold(Set(Held.allCases)) }
                    })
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
                            transfers.engine.control.whenFree("connect a link") { _ = transfers.connectLink(question) }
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
                    .pageSheet()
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
