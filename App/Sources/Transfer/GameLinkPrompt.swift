import MudletCore
import SwiftUI

extension ListedGame: TelnetLinkGame {}

extension View {
    /// What the app does with what other apps open with it (`ProfileTransfers.opened`): a `telnet://` or `telnets://`
    /// link (the game link prompt) and a `.zip` of a profile (the import sheet). `open` shows a game once it is
    /// connected, in whichever layout the app has.
    func profileTransfers(_ transfers: ProfileTransfers, games: [ListedGame], open: @escaping (String) -> Void)
        -> some View
    {
        transferHost()
            .environment(transfers)
            .onOpenURL { transfers.opened($0, games: games) }
            .onAppear { transfers.show = open }
    }

    /// Shows what other apps open with Mudlet over this screen while it is the one in front: the app's root, and each
    /// sheet that may be up as a file or a link arrives, as a screen a sheet covers can present nothing
    func transferHost() -> some View {
        modifier(TransferHost())
    }
}

private struct TransferHost: ViewModifier {
    @Environment(ProfileTransfers.self) private var transfers
    @State private var id = UUID()

    func body(content: Content) -> some View {
        let front = transfers.hosts.last == id
        content
            .onAppear { transfers.hostAppeared(id) }
            .onDisappear { transfers.hostGone(id) }
            .profileImportSheet(transfers, shown: transfers.importHost == id)
            .alert(
                Text(.gameLinkTitle),
                isPresented: Binding(
                    get: { front && transfers.linkQuestion != nil }, set: { if !$0 { transfers.linkQuestion = nil } }),
                presenting: transfers.linkQuestion
            ) { question in
                Button {
                    transfers.connectLink(question)
                } label: {
                    Text(.gameLinkConnect)
                }
                .keyboardShortcut(.defaultAction)
                Button(role: .cancel) {
                } label: {
                    Text(.cancel)
                }
            } message: { question in
                if question.game == nil {
                    Text(.gameLinkQuestionProfile(question.link.address, question.name))
                } else {
                    Text(.gameLinkQuestionGame(question.link.address, question.name))
                }
            }
            .alert(
                Text(.gameLinkRefusedTitle),
                isPresented: Binding(
                    get: { front && transfers.linkRefused }, set: { if !$0 { transfers.linkRefused = false } })
            ) {
                Button(role: .cancel) {
                } label: {
                    Text(.ok)
                }
            } message: {
                Text(.gameLinkRefusedText)
            }
            .alert(
                Text(.profileFileTitle),
                isPresented: Binding(
                    get: { front && transfers.importBusy }, set: { if !$0 { transfers.importBusy = false } })
            ) {
                Button(role: .cancel) {
                } label: {
                    Text(.ok)
                }
            } message: {
                Text(.profileFileBusy)
            }
            .sheet(
                item: Binding(
                    get: { transfers.linkDraftHost == id ? transfers.linkDraft : nil },
                    set: { if $0 == nil { transfers.linkDraftClosed() } })
            ) { draft in
                ProfileEditor(engine: transfers.engine, profile: nil, draft: draft.profile)
                    .environment(transfers)
            }
            .refusalAlert(
                Binding(get: { front ? transfers.linkRefusal : nil }, set: { transfers.linkRefusal = $0 }))
    }
}
