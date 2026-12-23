import Foundation

/// The player's own games as the start screen lays them out: the one to go on with, large; then the others open, and
/// those that are not. The engine's names ignore case, as `AppEngine.game(_:)`'s lookup does.
struct StartGames: Equatable {
    /// The game in front, or while none is open the one being opened, else the one last played
    let large: String?
    /// Whether that one is open
    let largeIsOpen: Bool
    /// The other games open
    let open: [String]
    /// The other profiles, in the engine's order
    let others: [String]

    /// `opening` is the profile a tap is opening, not yet a game.
    init(profiles: [String], open: [String], front: String?, opening: String?, lastPlayed: String?) {
        func same(_ name: String) -> (String) -> Bool {
            { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
        let closed = profiles.filter { profile in !open.contains(where: same(profile)) }
        if let large = front.flatMap({ open.first(where: same($0)) }) ?? open.first {
            self.large = large
            largeIsOpen = true
            self.open = open.filter { $0 != large }
            others = closed
        } else {
            // Not just the engine's first: a profile only added is before the one last played
            let large =
                opening.flatMap { closed.first(where: same($0)) }
                ?? lastPlayed.flatMap { closed.first(where: same($0)) } ?? closed.first
            self.large = large
            largeIsOpen = false
            self.open = []
            others = closed.filter { $0 != large }
        }
    }
}
