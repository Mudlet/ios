/// Which open games lie beside the one shown, as the title's swipe and the keyboard's switches see them (Android's
/// `GameTitle`): the next game is to the right, or to the left in a right-to-left layout, and none past either end.
struct GameSides: Equatable, Sendable {
    let previous: String?
    let next: String?

    /// The games before and after `shown` among the open `games`, in the order opened, the nearest on each side not
    /// `skipping`
    static func around(_ shown: String, in games: [String], skipping: Set<String> = []) -> GameSides {
        guard let at = games.firstIndex(of: shown) else { return GameSides(previous: nil, next: nil) }
        return GameSides(
            previous: games[..<at].last { !skipping.contains($0) },
            next: games[(at + 1)...].first { !skipping.contains($0) })
    }

    /// The game a slide to the left brings in from the right
    func leftward(rightToLeft: Bool) -> String? { rightToLeft ? previous : next }

    /// The game a slide to the right brings in from the left
    func rightward(rightToLeft: Bool) -> String? { rightToLeft ? next : previous }

    /// The game a slide `way` brings: -1 to the left, 1 to the right, none for 0
    func game(sliding way: Int, rightToLeft: Bool) -> String? {
        if way < 0 { return leftward(rightToLeft: rightToLeft) }
        if way > 0 { return rightward(rightToLeft: rightToLeft) }
        return nil
    }

    /// Whether a game brought `forward` (a later one) comes in from the right, as the swipe that would have brought it
    static func arrivesFromRight(forward: Bool, rightToLeft: Bool) -> Bool { forward != rightToLeft }
}

/// A game switched to by a key, and the side it slides in from, as a swipe would have brought it
struct GameArrival: Equatable, Sendable {
    let name: String
    let fromRight: Bool
}
