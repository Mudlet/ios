import SwiftUI

/// RootView's ways to show the open games, which the game screen switches with: the same way the profile list opens
/// one, so a switch shows the game beside the list in a regular width and in place of the one pushed over it in a
/// compact one.
struct GameNavigation {
    /// Brings the open game to the front and shows it, sliding in from the right or the left when a key
    /// brought it; false when it is not open
    var show: (_ name: String, _ fromRight: Bool?) -> Bool = { _, _ in false }
    /// Shows the profile list, to open another game
    var showProfiles: () -> Void = {}
    /// Shows the game switcher
    var showGames: () -> Void = {}
    /// The game a key last brought, until its title has slid in
    var arrival: GameArrival?
    var arrived: () -> Void = {}
    /// Whether the game switcher, its refusal to close a game or the notifications' explanation is over the game screen
    var covered = false
}

extension EnvironmentValues {
    @Entry var gameNavigation = GameNavigation()
}
