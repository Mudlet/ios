import Testing

@testable import Mudlet

// What the player reads when a picked file is refused: a reason of its own for each of the archive's refusals
@MainActor struct BackupTests {
    @Test func eachRefusalHasItsOwnReason() {
        let reasons = [
            ImportState.refused(.notAZip), .refused(.unreadableName), .refused(.notOneFolder),
            .refused(.severalFolders), .refused(.unsafePath), .refused(.noSave), .refused(.tooLarge),
        ].compactMap { state -> String? in
            guard case .refused(let refusal) = state else { return nil }
            return String(localized: refusal.why)
        }
        #expect(reasons.count == 7)
        #expect(Set(reasons).count == 7)
        #expect(reasons.allSatisfy { !$0.isEmpty })
    }
}
