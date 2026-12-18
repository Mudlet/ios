/// The game's "Diagonal directions" as its pad has them, on or not; no game, no switch for them
public struct PadDiagonals: Sendable, Hashable {
    public var game: String?
    public var on: Bool

    /// The pad's choice for the game, or with every way where there is no game (game empty); on is that game's switch
    public init(game: String, on: Bool) {
        self.game = game.isEmpty ? nil : game
        self.on = game.isEmpty || on
    }

    /// Whether the pad has key
    public func has(_ key: MovementKey) -> Bool { on || !key.diagonal }

    /// key, unless it is a way the pad lacks
    public func kept(_ key: MovementKey?) -> MovementKey? { key.flatMap { has($0) ? $0 : nil } }
}
