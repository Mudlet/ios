import Foundation
import MudletCore
import Testing

@testable import Mudlet

// What a problem report reads on the device: its header, where the engine keeps its profiles, and every password in the
// app's Keychain, under any service
struct ReportProblemTests {
    @Test func theHeaderNamesTheAppItsSourceAndTheDevice() {
        let info: [String: Any] = [
            "CFBundleIdentifier": "org.mudlet.mudlet", "CFBundleShortVersionString": "1.2", "CFBundleVersion": "34",
        ]
        let header = ReportCollector.header(
            now: Date(timeIntervalSince1970: 0), info: info, source: .testFlight,
            device: ["iOS: 18.0, iPhone iPhone16,2"])
        #expect(
            header == [
                "Mudlet for iOS problem report, 1970-01-01T00:00:00Z", "App: org.mudlet.mudlet 1.2 (34), TestFlight",
                "iOS: 18.0, iPhone iPhone16,2",
            ])
        let unknown = ReportCollector.header(now: Date(timeIntervalSince1970: 0), info: info, source: nil, device: [])
        #expect(unknown[1] == "App: org.mudlet.mudlet 1.2 (34), source unknown", "StoreKit could not say")
    }

    @Test func theEnginesProfilesAreWhereQtKeepsItsAppData() {
        #expect(
            ReportCollector.profilesFolder.pathComponents.suffix(6)
                == ["Library", "Application Support", "Mudlet", "Mudlet", "mudlet", "profiles"])
    }

    // The engine's QtKeychain entries are under services of Mudlet's own, which the report must find too
    @Test func everySecretInTheKeychainIsTakenOutWhateverItsService() throws {
        let engines = KeychainSecrets(service: "Mudlet-report-test-\(UUID().uuidString)")
        try engines.setSecret("engine-kept-Zq9", for: "character")
        defer { try? engines.removeSecret("character") }
        let passwords = try KeychainSecrets.everySecret()
        #expect(passwords.contains("engine-kept-Zq9"))
        let (redactor, complete) = reportRedaction(
            passwords: passwords, stored: StoredProfiles(names: [], hosts: [], logins: []), known: [], proxies: [])
        #expect(complete)
        #expect(redactor.redact("sent engine-kept-Zq9") == "sent \(Redactor.password)")
    }

    // A proxy the engine could not give now could not be taken out, so the log is left out
    @MainActor
    @Test func anOpenGamesProxyThatCannotBeReadLeavesTheLogOut() async {
        #expect(ReportCollector.engineKnows(nil).proxies == [])
        let report = await ReportCollector.collect(known: [], proxies: nil)
        #expect(report.text.contains(logWithheld))
    }
}
