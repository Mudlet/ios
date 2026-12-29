import Testing

@testable import Mudlet

@Suite struct KeyRepeatsTests {
    private let start = ContinuousClock.now

    @Test func aHeldKeysCallsAfterTheFirstAreRepeats() {
        var repeats = KeyRepeats()
        let calls = [0.0, 0.5, 0.6, 0.7, 3.2].map { repeats.isRepeat(released: 4, at: start + .seconds($0)) }
        #expect(calls == [false, true, true, true, true])
    }

    @Test func aKeyLetGoOfInBetweenIsPressedAgain() {
        var repeats = KeyRepeats()
        let calls = [(4, 0.0), (5, 0.1), (5, 0.2), (6, 0.3)].map {
            repeats.isRepeat(released: $0.0, at: start + .seconds($0.1))
        }
        #expect(calls == [false, false, true, false])
    }

    @Test func whereNoKeyIsSeenLetGoOfEachCallIsAPress() {
        var repeats = KeyRepeats()
        #expect(!repeats.isRepeat(released: nil, at: start))
        #expect(!repeats.isRepeat(released: nil, at: start + .seconds(0.1)))
    }

    // Let go of in another app
    @Test func aCallLongAfterTheLastIsNoRepeat() {
        var repeats = KeyRepeats()
        #expect(!repeats.isRepeat(released: 4, at: start))
        #expect(!repeats.isRepeat(released: 4, at: start + .seconds(4)))
    }
}
