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
        game.dismissCertificate(certificate)
        #expect(game.refusedCertificate == nil)
        // A second put-away, as the sheet's going after Cancel, keeps what the first put away
        game.dismissCertificate(certificate)
        game.certificateRefused(certificate)
        #expect(game.refusedCertificate == nil)
        game.certificateRefused(nil)
        game.certificateRefused(certificate)
        #expect(game.refusedCertificate == certificate)
    }

    @Test func theLastRefusedCertificateStaysForTheSettingsUntilOneIsLetThrough() {
        let game = game()
        let certificate = RefusedCertificate(issuedTo: "fake.example", selfSigned: true)
        game.certificateRefused(certificate)
        game.dismissCertificate(certificate)
        #expect(game.lastRefusedCertificate == certificate)
        game.certificateRefused(nil)
        #expect(game.lastRefusedCertificate == nil)
    }

    @Test func aCertificateAcceptedIsPutAwayAsOnAndroid() throws {
        let engine = FakeEngine(game: .demo)
        engine.configValues = ["sslIgnoreSelfSigned": .bool(false)]
        let game = GameSession(name: "Fake", engine: engine, app: AppSettings(store: MemorySettingsStore()))
        let certificate = RefusedCertificate(issuedTo: "fake.example", selfSigned: true)
        game.certificateRefused(certificate)
        try game.acceptCertificate(certificate, reconnectingTo: nil)
        game.certificateRefused(certificate)
        #expect(game.refusedCertificate == nil)
    }

    // The fake engine knows no setting, so it refuses the accept
    @Test func aCertificateWhoseAcceptIsRefusedIsAskedAgain() {
        let game = game()
        let certificate = RefusedCertificate(issuedTo: "fake.example", selfSigned: true)
        game.certificateRefused(certificate)
        #expect(throws: EngineRefusal.self) { try game.acceptCertificate(certificate, reconnectingTo: nil) }
        #expect(game.refusedCertificate == certificate)
        game.certificateRefused(certificate)
        #expect(game.refusedCertificate == certificate)
    }

    // The fake engine refuses every answer
    @Test func answeringOrPostponingTheSecureOfferPutsItAway() {
        let game = game()
        game.secureOffer(true)
        #expect(game.secureOffered)
        #expect(throws: EngineRefusal.self) { try game.answerSecureOffer(true) }
        #expect(!game.secureOffered)
        game.secureOffer(true)
        game.postponeSecureOffer()
        #expect(!game.secureOffered)
    }

    @Test func onlyTheCertificateShownIsPutAway() {
        let game = game()
        let first = RefusedCertificate(issuedTo: "fake.example", selfSigned: true)
        let second = RefusedCertificate(issuedTo: "other.example", expired: true)
        game.certificateRefused(first)
        game.certificateRefused(second)
        #expect(!game.dismissCertificate(first))
        #expect(game.refusedCertificate == second)
        #expect(game.dismissCertificate(second))
    }
}
