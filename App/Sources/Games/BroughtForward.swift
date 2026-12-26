import SwiftUI

/// The games shown in a window for something that came from outside it: a notification's tap, or a link in another app.
/// What such a game would be hidden behind closes then (`putAwayForAGame`), as Android's screens go, but for what holds
/// something the player typed (`staysForAGame`): the start screen's, a game's editor say, stays up over the game, which
/// shows as it is closed. A game's own would go with that game's screen, so another game waits until it is closed.
@MainActor @Observable
final class BroughtForward {
    /// How many there were, for what is up to close at each
    private(set) var times = 0
    private var staying: Set<UUID> = []
    private var stayingInAGame: Set<UUID> = []

    /// Whether another game's screen in this one's place would lose the player something
    var gameStays: Bool { !stayingInAGame.isEmpty }

    func again() {
        if staying.isEmpty { times += 1 }
    }

    fileprivate func set(_ view: UUID, stays: Bool, inAGame: Bool) {
        if stays { staying.insert(view) } else { staying.remove(view) }
        if stays, inAGame { stayingInAGame.insert(view) } else { stayingInAGame.remove(view) }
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
    /// typed and cleared again is still being typed
    func staysForAGame(open: Bool = true, typed: Bool) -> some View {
        modifier(StaysForAGame(open: open, typed: typed))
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
    @State private var id = UUID()
    @Environment(\.inAGame) private var inAGame
    // None in the transfers' own window, whose editor and import a game does not take the place of
    @Environment(BroughtForward.self) private var brought: BroughtForward?

    func body(content: Content) -> some View {
        content
            .onChange(of: open && typed, initial: true) {
                if open, typed { brought?.set(id, stays: true, inAGame: inAGame) }
            }
            .onChange(of: open) { if !open { brought?.set(id, stays: false, inAGame: inAGame) } }
            .onDisappear { brought?.set(id, stays: false, inAGame: inAGame) }
    }
}

/// What RootView does for a game brought forward, kept out of its body, which is as much as the compiler takes
struct BringsGamesForward: ViewModifier {
    let brought: BroughtForward
    /// Counts the games a link showed
    let linkShown: Int
    /// Closes the game switcher, which is this window's own
    let closeSwitcher: () -> Void

    func body(content: Content) -> some View {
        content
            .environment(brought)
            .onChange(of: linkShown) { brought.again() }
            .onChange(of: brought.times) { closeSwitcher() }
            .onChange(of: brought.gameStays) {
                if !brought.gameStays { GameNotifications.shared.gamesChanged() }
            }
    }
}
