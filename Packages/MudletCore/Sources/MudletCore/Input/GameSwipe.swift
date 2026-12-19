/// The slide of a switch between games (Android's `ui/game/GameSwipe`): a drag on the game title moves the front game
/// sideways with the finger, and a release past ``commit`` of the title's width, or a fling, slides it out and the game
/// beside it in; otherwise it springs back. Toward a side with no game it gives only a little, as a rubber band does.
/// The app animates the slides, telling this where they have got with ``slid(to:)``.
public struct GameSwipe: Sendable {
    /// How far, as a share of the title's width, a drag goes before its release switches games.
    public static let commit = 0.4
    /// How far the rubber band gives at most, as a share of the width.
    public static let band = 0.15

    /// How far the game has slid, as a share of its width, negative to the left.
    public private(set) var offset = 0.0

    // The drag so far, before the rubber band
    private var dragged = 0.0

    public init() {}

    /// A drag begins, taking over from a slide still running.
    public mutating func startDrag() { dragged = offset }

    /// The finger moved `share` of the title's width; `canLeft` and `canRight` say whether a game is that way.
    public mutating func drag(_ share: Double, canLeft: Bool, canRight: Bool) {
        dragged += share
        let toNoGame = (dragged < 0 && !canLeft) || (dragged > 0 && !canRight)
        offset = toNoGame ? dragged * Self.band / (Self.band + abs(dragged)) : min(max(dragged, -1), 1)
    }

    /// The finger lifted, flinging left (-1), right (1) or not (0): the way the game slides out, -1 left, 1 right, or 0
    /// to spring back. A fling against the way the game was dragged springs back, as does one toward no game.
    public func direction(fling: Int, canLeft: Bool, canRight: Bool) -> Int {
        var way = 0
        if fling != 0 {
            way = fling == (offset < 0 ? -1 : offset > 0 ? 1 : 0) ? fling : 0
        } else if abs(offset) >= Self.commit {
            way = offset < 0 ? -1 : 1
        }
        return (way < 0 && !canLeft) || (way > 0 && !canRight) ? 0 : way
    }

    /// Where a slide's animation has got.
    public mutating func slid(to offset: Double) { self.offset = offset }
}
