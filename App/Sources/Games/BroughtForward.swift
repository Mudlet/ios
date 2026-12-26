import SwiftUI

/// Counts the games shown for something that came from outside the app's window: a notification's tap, or a link in
/// another app. The screens such a game would be hidden behind close then (`putAwayForAGame`), as Android's go.
@MainActor @Observable
final class BroughtForward {
    private(set) var times = 0

    func again() { times += 1 }
}

extension View {
    /// Closes what this view has up, or itself, as a game is brought forward over it
    func putAwayForAGame(_ close: @escaping () -> Void) -> some View { modifier(PutAwayForAGame(close: close)) }
}

private struct PutAwayForAGame: ViewModifier {
    let close: () -> Void
    // None in the transfers' own window, whose editor and import are the player's to finish
    @Environment(BroughtForward.self) private var brought: BroughtForward?

    func body(content: Content) -> some View {
        content.onChange(of: brought?.times) { before, now in
            if before != nil, now != nil { close() }
        }
    }
}
