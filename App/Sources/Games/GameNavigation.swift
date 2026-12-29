import SwiftUI

/// RootView's ways to show the open games, which the game screen switches with: the same way the start screen opens
/// one, so a switch shows the game beside the list in a regular width and in place of the one pushed over it in a
/// compact one.
struct GameNavigation {
    /// Brings the open game to the front and shows it, sliding in from the right or the left when a key
    /// brought it; false when it is not open
    var show: (_ name: String, _ fromRight: Bool?) -> Bool = { _, _ in false }
    /// Shows the start screen, to open another game
    var showProfiles: () -> Void = {}
    /// Shows the game switcher
    var showGames: () -> Void = {}
    /// Whether the switcher shows, over the game a pick in it brings, or a field is still to have its keys back after it
    /// (`SwitcherKeyboard`)
    var gamesShown = false
    /// Whether an iPad's list is over the game, and has the hardware keyboard's keys
    var listOver = false
    /// The list has a hardware keyboard that a field of the game's is to have back
    var listHasKeys = false
    /// The game a key last brought, until its title has slid in
    var arrival: GameArrival?
    var arrived: () -> Void = {}
    /// The window the view is in, which is to say what the engine refuses later (`AppEngine.lateRefusal`)
    var window: UUID?
}

extension EnvironmentValues {
    @Entry var gameNavigation = GameNavigation()
}
