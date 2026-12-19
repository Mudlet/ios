/// What the screen reader is to say of a script's `announce()` (IFrontend.announce), as Android's ProfileSession has
/// it: one from a game other than the one in front is said with that game's name, so the player knows whose it is,
/// and never interrupts what the front game is saying.
public struct ScriptAnnouncement: Sendable, Equatable {
    public let text: String
    /// The game to name before the text: set only for one not in front
    public let game: String?
    /// Whether it interrupts what the screen reader is saying
    public let assertive: Bool

    /// Nil for text with nothing to say
    public init?(_ text: String, assertive: Bool, game: String, front: String?) {
        guard !text.allSatisfy(\.isWhitespace) else { return nil }
        let inFront = game == front
        self.text = text
        self.game = inFront ? nil : game
        self.assertive = inFront && assertive
    }
}
