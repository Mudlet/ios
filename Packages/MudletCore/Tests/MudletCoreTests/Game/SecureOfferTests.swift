import MudletCore
import Testing

@MainActor struct SecureOfferTests {
    @Test func anOfferIsAskedUntilPutOffAndAskedAgainWhenMadeAnew() {
        let offer = SecureOffer()
        #expect(!offer.asking)
        offer.offer(true)
        #expect(offer.asking)
        offer.putOffNow()
        #expect(!offer.asking)
        offer.offer(true)
        #expect(!offer.asking)
        offer.offer(false)
        offer.offer(true)
        #expect(offer.asking)
    }

    @Test func anAnswerTheEngineTakesEndsTheQuestion() {
        let offer = SecureOffer()
        offer.offer(true)
        var answered: [Bool] = []
        offer.answer(true) { answered.append($0) }
        #expect(answered == [true])
        #expect(!offer.asking)
        #expect(offer.refusal == nil)
    }

    @Test func aRefusedAnswerIsKeptToReadAndTheQuestionStays() {
        let offer = SecureOffer()
        offer.offer(true)
        offer.answer(false) { (_: Bool) throws(EngineRefusal) in throw EngineRefusal("not connected") }
        #expect(offer.refusal == "not connected")
        #expect(offer.asking)
        offer.refusalShown()
        #expect(offer.refusal == nil)
    }
}
