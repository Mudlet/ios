import SwiftUI

/// The games shown in a window for something that came from outside it: a notification's tap, or a link in another app.
/// What such a game would be hidden behind closes then (`putAwayForAGame`), as Android's screens go. Unless the player
/// would lose something typed there (`keepsGamesWaiting`): the tapped game then waits for it to be closed or finished.
@MainActor @Observable
final class BroughtForward {
    /// How many there were, for what is up to close at each
    private(set) var times = 0
    private var typedIn: Set<UUID> = []

    /// Whether something typed would be lost, as a game takes the place of what it is typed in
    var waits: Bool { !typedIn.isEmpty }

    func again() {
        if !waits { times += 1 }
    }

    fileprivate func set(_ view: UUID, typedIn typed: Bool) {
        if typed { typedIn.insert(view) } else { typedIn.remove(view) }
    }
}

extension View {
    /// Closes what this view has up as a game is brought forward over it
    func putAwayForAGame(_ close: @escaping () -> Void) -> some View { modifier(PutAwayForAGame(close: close)) }

    /// Has a tapped notification's game wait while this view holds something typed that would go with it
    func keepsGamesWaiting(while typed: Bool) -> some View { modifier(KeepsGamesWaiting(typed: typed)) }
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

private struct KeepsGamesWaiting: ViewModifier {
    let typed: Bool
    @State private var id = UUID()
    // None in the transfers' own window, whose editor and import a game does not take the place of
    @Environment(BroughtForward.self) private var brought: BroughtForward?

    func body(content: Content) -> some View {
        content
            .onChange(of: typed, initial: true) { brought?.set(id, typedIn: typed) }
            .onDisappear { brought?.set(id, typedIn: false) }
    }
}

/// What RootView does for a game brought forward, kept out of its body, which is as much as the compiler takes
struct BringsGamesForward: ViewModifier {
    let brought: BroughtForward
    /// Counts the games a link showed
    let linkShown: Int
    let shown: Int?
    /// Closes the game switcher, which is this window's own
    let closeSwitcher: () -> Void

    func body(content: Content) -> some View {
        content
            .environment(brought)
            .onChange(of: linkShown) { brought.again() }
            .onChange(of: brought.times) { closeSwitcher() }
            // A game tapped for while it still loaded, or while something was typed
            .onChange(of: shown) { GameNotifications.shared.gamesChanged() }
            .onChange(of: brought.waits) {
                if !brought.waits { GameNotifications.shared.gamesChanged() }
            }
    }
}
