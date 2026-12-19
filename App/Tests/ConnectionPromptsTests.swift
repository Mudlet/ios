import MudletCore
import MudletCoreTesting
import Testing

@testable import Mudlet

@MainActor
struct ConnectionPromptsTests {
    private func game() -> GameSession {
        GameSession(name: "Fake", engine: FakeEngine(game: .demo), app: AppSettings(store: MemorySettingsStore()))
    }

    @Test func aCertificatePutAwayIsNotAskedAgainUntilAnotherRefusal() {
        let game = game()
        let certificate = RefusedCertificate(issuedTo: "fake.example", selfSigned: true)
        game.certificateRefused(certificate)
        #expect(game.refusedCertificate == certificate)
        game.dismissCertificate()
        #expect(game.refusedCertificate == nil)
        game.certificateRefused(certificate)
        #expect(game.refusedCertificate == nil)
        game.certificateRefused(nil)
        game.certificateRefused(certificate)
        #expect(game.refusedCertificate == certificate)
    }

    @Test func answeringTheSecureOfferPutsItAway() {
        let game = game()
        game.secureOffer(true)
        #expect(game.secureOffered)
        #expect(throws: EngineRefusal.self) { try game.answerSecureOffer(true) }
        #expect(!game.secureOffered)
    }
}
