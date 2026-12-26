import SwiftUI

/// The games shown in a window for something that came from outside it: a notification's tap, or a link in another app.
/// What such a game would be hidden behind closes then (`putAwayForAGame`), as Android's screens go, but for what holds
/// something the player typed (`staysForAGame`): the start screen's, a game's editor say, stays up over the game, which
/// shows as it is closed. A game's own would go with that game's screen, or with its map as the text comes to the
/// front, so the game to show waits until it is closed.
@MainActor @Observable
final class BroughtForward {
    /// How many there were, for what is up to close at each
    private(set) var times = 0
    private var staying: Set<UUID> = []
    private var stayingInAGame: Set<UUID> = []
    /// A game was brought forward under what stays, whose own screens are still to close
    private var waits = false
    /// What to show once `gameStays` no longer holds
    enum Held: Equatable {
        case tapped(String)
        /// What the engine has in front by then, as another game came to it
        case front
    }
    private var held: Held?
    /// Says of a tapped game that it opens once the form in front is closed, for that form to show
    fileprivate(set) var notice: ToastMessage?

    /// Whether another game's screen in this one's place, or this one's text over its map, would lose the player
    /// something
    var gameStays: Bool { !stayingInAGame.isEmpty }

    /// `game` where it is a tapped notification's, whose player would else see nothing happen
    func again(_ game: String? = nil) {
        guard !staying.isEmpty else {
            times += 1
            return
        }
        waits = true
        if let game { say(game) }
    }

    /// Has the tapped game wait while `gameStays`
    func hold(tapped game: String) {
        held = .tapped(game)
        say(game)
    }

    /// Has the game that came to the front wait, but not in the place of a tapped one
    func hold(front game: String) {
        if case .tapped = held { return }
        held = .front
        say(game)
    }

    /// What was held, no longer; nil without any, or once the player went to another
    func takeHeld() -> Held? {
        defer { held = nil }
        return held
    }

    private func say(_ game: String) { notice = ToastMessage(String(localized: .gameOpensOnClose(game))) }

    func stays(_ view: UUID, inAGame: Bool) {
        staying.insert(view)
        if inAGame { stayingInAGame.insert(view) }
    }

    /// `closes` where what the view was over is to go with it
    func goes(_ view: UUID, closes: Bool = true) {
        guard staying.remove(view) != nil else { return }
        stayingInAGame.remove(view)
        guard staying.isEmpty else { return }
        notice = nil
        guard waits else { return }
        waits = false
        if closes { times += 1 }
    }
}

extension EnvironmentValues {
    /// Whether the view is a game screen's, or over it, and goes as another game takes its place
    @Entry var inAGame = false
}

extension View {
    /// Closes what this view has up as a game is brought forward over it
    func putAwayForAGame(_ close: @escaping () -> Void) -> some View { modifier(PutAwayForAGame(close: close)) }

    /// Keeps what is open up as a game is brought forward, once something was typed in it and until it closes: what was
    /// typed and cleared again is still being typed. What it was over closes with it then, for the game brought
    /// forward.
    func staysForAGame(open: Bool, typed: Bool) -> some View {
        modifier(StaysForAGame(open: open, typed: typed, closes: true))
    }

    /// The same of a form that is open while it is there, which says that the game waits
    func staysForAGame(typed: Bool) -> some View {
        staysForAGame(open: true, typed: typed).modifier(SaysWhatWaits())
    }

    /// Keeps the view up as a game is brought forward while something typed in it is still to be sent. It stays up once
    /// that is, too: the player is at it.
    func staysForAGame(unsent: Bool) -> some View {
        modifier(StaysForAGame(open: unsent, typed: true, closes: false))
    }
}

private struct PutAwayForAGame: ViewModifier {
    let close: () -> Void
    @Environment(BroughtForward.self) private var brought: BroughtForward?

    func body(content: Content) -> some View {
        content.onChange(of: brought?.times) { before, now in
            if before != nil, now != nil { close() }
        }
    }
}

private struct StaysForAGame: ViewModifier {
    let open: Bool
    let typed: Bool
    let closes: Bool
    @State private var id = UUID()
    @Environment(\.inAGame) private var inAGame
    // None in the transfers' own window, whose editor and import a game does not take the place of
    @Environment(BroughtForward.self) private var brought: BroughtForward?

    func body(content: Content) -> some View {
        content
            .onChange(of: open && typed, initial: true) {
                if open, typed { brought?.stays(id, inAGame: inAGame) }
            }
            .onChange(of: open) { if !open { brought?.goes(id, closes: closes) } }
            .onDisappear { brought?.goes(id, closes: closes) }
    }
}

private struct SaysWhatWaits: ViewModifier {
    @Environment(BroughtForward.self) private var brought: BroughtForward?

    func body(content: Content) -> some View {
        content.toastNotice(Binding(get: { brought?.notice }, set: { brought?.notice = $0 }))
    }
}

/// What RootView does for a game brought forward, kept out of its body, which is as much as the compiler takes
struct BringsGamesForward: ViewModifier {
    let brought: BroughtForward
    /// Counts the games a link showed
    let linkShown: Int
    /// Closes the game switcher, which is this window's own
    let closeSwitcher: () -> Void
    /// Shows what was held
    let release: (BroughtForward.Held) -> Void

    func body(content: Content) -> some View {
        content
            .environment(brought)
            .onChange(of: linkShown) { brought.again() }
            .onChange(of: brought.times) { closeSwitcher() }
            .onChange(of: brought.gameStays) {
                if !brought.gameStays, let held = brought.takeHeld() { release(held) }
            }
    }
}
