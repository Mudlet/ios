@testable import MudletCore
import Testing

// Which ways a game's pad has with "Diagonal directions" on or off: the rules Android's MovementPadDiagonalsTest
// tries on the game screen
@Suite struct PadDiagonalsTests {
    private let diagonals: [MovementKey] = [.northeast, .southeast, .southwest, .northwest]

    @Test func aGameWithThemOffHasEveryWayButTheDiagonals() {
        let off = PadDiagonals(game: "Fake MUD", on: false)
        #expect(off.game == "Fake MUD")
        #expect(MovementKey.allCases.filter(off.has) == MovementKey.allCases.filter { !diagonals.contains($0) })
        #expect(MovementKey.allCases.allSatisfy(PadDiagonals(game: "Fake MUD", on: true).has))
    }

    @Test func withNoGameThereIsNoSwitchAndEveryWay() {
        let none = PadDiagonals(game: "", on: false)
        #expect(none.game == nil)
        #expect(none.on)
        #expect(MovementKey.allCases.allSatisfy(none.has))
    }

    @Test func theThumbPadsMiddleKeyDoesNotWalkADiagonalAgainOnceTheyAreOff() {
        let off = PadDiagonals(game: "Fake MUD", on: false)
        #expect(off.kept(.northeast) == nil)
        #expect(off.kept(.east) == .east)
        #expect(off.kept(nil) == nil)
        #expect(PadDiagonals(game: "Fake MUD", on: true).kept(.northeast) == .northeast)
    }
}
