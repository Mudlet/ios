import Testing

@testable import Mudlet

struct GameSidesTests {
    private let games = ["Alpha", "Beta", "Gamma"]

    @Test func theGamesBesideStopAtTheEnds() {
        #expect(GameSides.around("Alpha", in: games) == GameSides(previous: nil, next: "Beta"))
        #expect(GameSides.around("Beta", in: games) == GameSides(previous: "Alpha", next: "Gamma"))
        #expect(GameSides.around("Gamma", in: games) == GameSides(previous: "Beta", next: nil))
        #expect(GameSides.around("Delta", in: games) == GameSides(previous: nil, next: nil))
    }

    @Test func aSlideToTheLeftBringsTheNextGame_orThePreviousRightToLeft() {
        let beta = GameSides.around("Beta", in: games)
        #expect(beta.game(sliding: -1, rightToLeft: false) == "Gamma")
        #expect(beta.game(sliding: 1, rightToLeft: false) == "Alpha")
        #expect(beta.game(sliding: -1, rightToLeft: true) == "Alpha")
        #expect(beta.game(sliding: 1, rightToLeft: true) == "Gamma")
        #expect(beta.game(sliding: 0, rightToLeft: false) == nil)
        #expect(GameSides.around("Gamma", in: games).game(sliding: -1, rightToLeft: false) == nil)
    }

    @Test func aLaterGameComesInFromTheRight_orTheLeftRightToLeft() {
        #expect(GameSides.arrivesFromRight(forward: true, rightToLeft: false))
        #expect(!GameSides.arrivesFromRight(forward: false, rightToLeft: false))
        #expect(!GameSides.arrivesFromRight(forward: true, rightToLeft: true))
        #expect(GameSides.arrivesFromRight(forward: false, rightToLeft: true))
    }
}
