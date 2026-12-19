import MudletCore
import SwiftUI

extension ListedGame: TelnetLinkGame {}

extension View {
    /// What the app does with what other apps open with it: a `telnet://` or `telnets://` link (the game link prompt)
    /// and a `.zip` of a profile (the import sheet). `open` shows a game once it is connected, in whichever layout the
    /// app has.
    func profileTransfers(_ transfers: ProfileTransfers, games: [ListedGame], open: @escaping (String) -> Void)
        -> some View
    {
        modifier(ProfileTransfersModifier(transfers: transfers, games: games, open: open))
    }
}

/// A link opened from outside the app does what desktop's handleTelnetUri does (Android's `GameLinkPrompt.kt`): the
/// player's profile at its address, or the game of Mudlet's there they have no profile for yet, connects once they
/// have said yes to a question that names the address, as desktop's connectFromGameLink asks; any other address opens
/// a new game's editor filled in from the link, which connects nothing. A link never changes a saved profile.
private struct ProfileTransfersModifier: ViewModifier {
    let transfers: ProfileTransfers
    let games: [ListedGame]
    let open: (String) -> Void

    @State private var question: LinkQuestion?
    @State private var refusedLink = false
    @State private var busyImport = false
    @State private var newProfile: LinkDraft?
    @State private var refusal: String?

    func body(content: Content) -> some View {
        content
            .environment(transfers)
            .onOpenURL(perform: opened)
            .profileImportSheet(transfers)
            .alert(
                Text(.gameLinkTitle),
                isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
                presenting: question
            ) { question in
                Button {
                    connect(question)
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
            .alert(Text(.gameLinkRefusedTitle), isPresented: $refusedLink) {
                Button(role: .cancel) {
                } label: {
                    Text(.ok)
                }
            } message: {
                Text(.gameLinkRefusedText)
            }
            .alert(Text(.profileFileTitle), isPresented: $busyImport) {
                Button(role: .cancel) {
                } label: {
                    Text(.ok)
                }
            } message: {
                Text(.profileFileBusy)
            }
            .sheet(item: $newProfile) { draft in
                ProfileEditor(engine: transfers.engine, profile: nil, draft: draft.profile)
                    .environment(transfers)
            }
            .refusalAlert($refusal)
    }

    private func opened(_ url: URL) {
        if url.isFileURL {
            if !transfers.importOpened(url) { busyImport = true }
            return
        }
        guard let link = TelnetLink.parse(url) else {
            refusedLink = true
            return
        }
        let profiles = transfers.engine.profiles
        let addresses = profiles.map { ProfileAddress(name: $0.name, host: $0.host, port: $0.port) }
        let offered = ListedGames.offered(games, profiles: addresses)
        switch link.target(profiles: profiles, offered: offered, gameNames: games.map(\.name)) {
        case .profile(let profile):
            question = LinkQuestion(link: link, name: profile.name, game: nil)
        case .game(let game):
            question = LinkQuestion(link: link, name: game.name, game: game)
        case .newProfile(let profile):
            let draft =
                profile
                ?? Profile(name: "", host: link.host, port: link.port, tls: link.tls, login: link.login)
            newProfile = LinkDraft(profile: draft)
        }
    }

    /// As the profile list's tap: an open game comes to the front, else it opens beside the others and connects
    private func connect(_ question: LinkQuestion) {
        let engine = transfers.engine
        var name = question.name
        do {
            if let game = question.game {
                if let profile = question.link.profileIn(engine.profiles) {
                    // One the player added meanwhile at the link's address, as from another window
                    name = profile.name
                } else if ProfileArchive.taken(engine.profiles.map(\.name), game.name) != nil {
                    // One of the game's name added meanwhile at another address: the question named this one
                    refusal = String(localized: .gameLinkChanged(question.link.address))
                    return
                } else if let taken = ProfileArchive.taken(transfers.takenNames(), game.name) {
                    // A folder the engine has not listed yet, as an import's, which a save would write over
                    refusal = String(localized: .profileNameTaken(taken))
                    return
                } else {
                    // Before the profile is saved: once it is, the same link connects it as the player's own, and
                    // would send a password an earlier profile of the game's name left behind
                    guard transfers.forgetLeftPasswords(game.name) else {
                        refusal = String(localized: .profileLinkPasswordNotCleared(game.name))
                        return
                    }
                    try engine.save(
                        Profile(name: game.name, host: game.host, port: game.port, tls: game.tls), password: nil)
                }
            }
            if engine.game(name) != nil {
                engine.control.setFront(name)
            } else if try engine.connect(name) == nil {
                return
            }
            open(name)
        } catch {
            refusal = String(describing: error)
        }
    }
}

/// The question a link to a known address asks; game is Mudlet's game the player has yet to add
private struct LinkQuestion {
    let link: TelnetLink
    let name: String
    let game: ListedGame?
}

private struct LinkDraft: Identifiable {
    let id = UUID()
    let profile: Profile
}
