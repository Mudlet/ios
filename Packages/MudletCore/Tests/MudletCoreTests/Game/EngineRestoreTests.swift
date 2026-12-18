import Testing
@testable import MudletCore

struct EngineRestoreTests {
    @Test func readsEachPhaseWithItsDetail() {
        #expect(EngineRestore.of("restoring Aardwolf") == .restoring(profile: "Aardwolf"))
        #expect(EngineRestore.of("restored Aardwolf") == .restored(profile: "Aardwolf"))
        #expect(EngineRestore.of("waiting 10 aardmud.org:23") == .waiting(seconds: "10", target: "aardmud.org:23"))
        #expect(EngineRestore.of("reconnecting aardmud.org:23") == .reconnecting(target: "aardmud.org:23"))
        #expect(EngineRestore.of("reconnected aardmud.org:23") == .reconnected(target: "aardmud.org:23"))
        #expect(EngineRestore.of("retrying aardmud.org:23") == .retrying(target: "aardmud.org:23"))
        #expect(EngineRestore.of("notReconnected aardmud.org:23") == .notReconnected(target: "aardmud.org:23"))
        #expect(EngineRestore.of("cancelled") == .cancelled)
        #expect(EngineRestore.of("failed no such profile") == .failed(reason: "no such profile"))
        #expect(EngineRestore.of("gaveUp 3 10") == .gaveUp(times: "3", minutes: "10"))
    }

    @Test func everyPhaseHasItsOwnCase() {
        for phase in EngineRestore.phases {
            #expect(EngineRestore.of("\(phase) x") != .other(value: "\(phase) x"), "\(phase) falls through to the generic case")
        }
    }

    @Test func aMarkerOnlyForANewValue() {
        #expect(EngineRestore.marker(previous: nil, value: "reconnected h:23") == .reconnected(target: "h:23"))
        #expect(EngineRestore.marker(previous: "reconnecting h:23", value: "reconnected h:23") == .reconnected(target: "h:23"))
        // The same value again, as every attach resends it, or a batch with no restore status
        #expect(EngineRestore.marker(previous: "reconnected h:23", value: "reconnected h:23") == nil)
        #expect(EngineRestore.marker(previous: "reconnected h:23", value: nil) == nil)
        #expect(EngineRestore.marker(previous: nil, value: nil) == nil)
    }

    @Test func anUnknownPhaseIsShownAsItCame() {
        #expect(EngineRestore.of("rebooting the moon") == .other(value: "rebooting the moon"))
    }
}
