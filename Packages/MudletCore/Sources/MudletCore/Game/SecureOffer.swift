import Observation

/// A game's offer of its secure port (IFrontend.secureOffer), as Android's `ProfileSession` keeps it: asked while the
/// game offers it, until the player answers or puts it off, and asked again when the game offers it anew.
@MainActor
@Observable
public final class SecureOffer {
    /// The game offers its secure port now
    public private(set) var offered = false
    /// The player put the offer off without answering
    public private(set) var putOff = false
    /// Why the last answer was not taken, until `refusalShown()`
    public private(set) var refusal: String?

    public init() {}

    /// Whether to ask the player now
    public var asking: Bool { offered && !putOff }

    /// IFrontend.secureOffer: an offer that starts again is asked again.
    public func offer(_ offered: Bool) {
        if offered && !self.offered { putOff = false }
        self.offered = offered
    }

    /// The player closed the question without answering: desktop has only Yes and No, and No turns the offer off for
    /// good, so this is neither.
    public func putOffNow() {
        putOff = true
    }

    /// Answers the offer through engine (IEngine.answerSecureOffer): yes moves the game to its secure port and
    /// connects there, no connects again as before and stops the offer. What the engine refuses is kept for the
    /// player to read, and the question stays.
    public func answer(_ accept: Bool, engine: (Bool) throws(EngineRefusal) -> Void) {
        do {
            try engine(accept)
            putOff = true
        } catch {
            refusal = error.reason
        }
    }

    public func refusalShown() {
        refusal = nil
    }
}
