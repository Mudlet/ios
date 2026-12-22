import Foundation
import MudletCore
import MudletCoreTesting
import OSLog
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
            engine: EngineInfo(version: "5.1.0", commit: "6c9a182"), device: ["iOS: 18.0, iPhone iPhone16,2"],
            lastRun: .crashed)
        #expect(
            header == [
                "Mudlet for iOS problem report, 1970-01-01T00:00:00Z", "App: org.mudlet.mudlet 1.2 (34), TestFlight",
                "Engine: Mudlet 5.1.0, commit 6c9a182", "iOS: 18.0, iPhone iPhone16,2",
                "Last run: ended in front: a crash, or stopped for not responding",
            ])
        let unknown = ReportCollector.header(
            now: Date(timeIntervalSince1970: 0), info: info, source: nil, engine: EngineInfo(version: "", commit: ""),
            device: [], lastRun: .clean)
        #expect(unknown[2] == "Engine: Mudlet unknown, commit unknown")
        #expect(unknown[1] == "App: org.mudlet.mudlet 1.2 (34), source unknown", "StoreKit could not say")
        let built = ReportCollector.header(
            now: Date(timeIntervalSince1970: 0), info: info.merging(["MudletCommit": "0a1b2c3"]) { $1 }, source: nil,
            engine: EngineInfo(version: "", commit: ""), device: [], lastRun: .clean)
        #expect(built[1] == "App: org.mudlet.mudlet 1.2 (34), source unknown, commit 0a1b2c3")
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

    @MainActor
    private func engineWithAGame(proxy: Proxy?) throws -> AppEngine {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Zq9Realm", host: "zq9.example")])
        let engine = AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: control,
            settings: AppSettings(store: MemorySettingsStore()))
        control.host = engine
        let game = try #require(try engine.connect("Zq9Realm"))
        let fake = try #require(game.engine as? FakeEngine)
        if let proxy { fake.proxySettings = proxy } else { fake.refusesProxy = true }
        return engine
    }

    // A proxy the engine could not give now could not be taken out, so the log is left out
    @MainActor
    @Test func anOpenGamesProxyThatCannotBeReadLeavesTheLogOut() async throws {
        #expect(ReportCollector.engineKnows(nil).proxies == [], "no engine, nothing to take out")
        let knows = ReportCollector.engineKnows(try engineWithAGame(proxy: nil))
        #expect(knows.proxies == nil)
        #expect(knows.profiles.map(\.name) == ["Zq9Realm"])
        _ = try #require(try? KeychainSecrets.everySecret(), "the test host reads the Keychain")
        let report = await ReportCollector.collect(knows, folder: try profilesFolder())
        #expect(report.text.contains(logWithheld))
        #expect(report.header.last == "Not read: an open game's proxy", "the issue says why")
    }

    // The profiles and proxies the engine lists now are taken out of the log, which is kept
    @MainActor
    @Test func whatTheEngineListsIsTakenOutOfTheLog() async throws {
        let proxy = Proxy(use: true, host: "socks-Qx7.example", port: 1080, user: "qx7-login")
        let knows = ReportCollector.engineKnows(try engineWithAGame(proxy: proxy))
        #expect(knows.proxies == [proxy])
        let marker = UUID().uuidString
        Logger(subsystem: "org.mudlet.mudlet", category: "ReportTest").notice(
            "\(marker, privacy: .public) Zq9Realm zq9.example socks-Qx7.example qx7-login")
        _ = try #require(try? KeychainSecrets.everySecret(), "the test host reads the Keychain")
        let report = await ReportCollector.collect(knows, folder: try profilesFolder())
        #expect(!report.text.contains(logWithheld), "the Keychain and the folders are read in the test host")
        #expect(report.text.contains(marker), "this run's log is read")
        for secret in ["Zq9Realm", "zq9.example", "socks-Qx7.example", "qx7-login"] {
            #expect(!report.text.contains(secret))
        }
    }

    // With the profile folders missing while the engine lists a profile, the profiles are elsewhere, so what they hold
    // could not be taken out
    @Test func profileFoldersMissingWhileTheEngineListsAProfileLeaveTheLogOut() async throws {
        _ = try #require(try? KeychainSecrets.everySecret(), "the test host reads the Keychain")
        let missing = FileManager.default.temporaryDirectory.appending(component: "missing-\(UUID().uuidString)")
        let listed = await ReportCollector.collect(
            EngineKnows(profiles: [Profile(name: "Zq9Realm", host: "zq9.example")], proxies: []), folder: missing)
        #expect(listed.text.contains(logWithheld))
        #expect(listed.header.last == "Not read: the profile folders")
        let none = await ReportCollector.collect(.noEngine, folder: missing)
        #expect(!none.text.contains(logWithheld), "no profiles yet, so no folders")
    }

    private func profilesFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(component: "profiles-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
