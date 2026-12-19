import Foundation
import Testing

@testable import MudletCore

// What iOS's backups and a new phone take: Android's BackupRulesTest, for the one list iOS has
@Suite final class BackupScopeTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("backup-scope-\(UUID().uuidString)", isDirectory: true)
    private var data: URL { root.appendingPathComponent("data", isDirectory: true) }
    private var suggest: URL { root.appendingPathComponent("suggest", isDirectory: true) }
    private let suite = "BackupScopeTests-\(UUID().uuidString)"

    deinit {
        try? FileManager.default.removeItem(at: root)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    @Test func theStoredNamesAreUnchanged() {
        // A rename orphans the marker on every device, which then forgets its own state once
        #expect(BackupScope.markerName == "on-this-device")
        #expect(BackupScope.engineStateNames == ["engine-session.json", "engine-stopped"])
    }

    @Test func leavesOutTheLogsSecretsEngineStateAndSuggestionsButNotThePinsOrTheProfiles() throws {
        try write("mudlet/Mudlet.ini", "[General]")
        try write("mudlet/profiles/My Game/current/2026-11-17#10-00-00.xml", "<MudletPackage/>")
        try write("mudlet/profiles/My Game/current/2026-11-18#10-00-00.xml", "<MudletPackage/>")
        try write("mudlet/profiles/My Game/map/2026-11-17#10-00-00map.dat", "map")
        try write("mudlet/profiles/My Game/url", "game.example")
        try write("mudlet/profiles/My Game/log/20261117.html", "the game's text")
        try write("mudlet/profiles/My Game/log/replay.dat", "replay")
        try write("mudlet/profiles/My Game/Password", "hunter2")
        try write("mudlet/profiles/My Game/irc_password", "irc")
        try write("mudlet/profiles/My Game/encryption_key", "key")
        try write("mudlet/profiles/My Game/reconnect", "{}")
        try write("mudlet/profiles/My Game/passwords/character.dat", "secret")
        // Only the profile's own items: a package's file of the same name is the package's
        try write("mudlet/profiles/My Game/mypackage/password", "a package's")
        try write("mudlet/profiles/My Game/mypackage/log/notes.txt", "a package's")
        try write("mudlet/profiles/Other/log/20261117.txt", "text")
        try write("mudlet/profiles/a file", "not a profile")
        // MudletApp::credentialFilesRoot() under a root the app chose, which it keeps passwords in off Android
        try write("mudlet/credentials/profiles/My Game/encryption_key", "key")
        try write("mudlet/credentials/profiles/My Game/passwords/reconnect", "token")
        try write("engine-session.json", "{}")
        try write("engine-stopped", "")
        try write(BackupScope.markerName, "")
        try write("My+Game.txt", "mudlet-suggest 1", in: suggest)
        try write("My+Game.pins", "mudlet-pins 1", in: suggest)
        try write("My+Game.txt.tmp", "what the player typed", in: suggest)
        // A pins save's file before its rename: a mark on it would go with it onto the pinned commands
        try write("My+Game.pins.tmp", "mudlet-pins 1", in: suggest)

        let excluded = BackupScope.excluded(dataFolder: data, suggestionsFolder: suggest)

        #expect(
            Set(excluded.map { relative($0) }) == [
                "data/on-this-device", "data/engine-session.json", "data/engine-stopped",
                "data/mudlet/profiles/My Game/log", "data/mudlet/profiles/My Game/Password",
                "data/mudlet/profiles/My Game/irc_password", "data/mudlet/profiles/My Game/encryption_key",
                "data/mudlet/profiles/My Game/reconnect", "data/mudlet/profiles/My Game/passwords",
                "data/mudlet/profiles/Other/log", "data/mudlet/credentials",
                "suggest/My+Game.txt", "suggest/My+Game.txt.tmp",
            ])
    }

    @Test func listsNothingWhereThereIsNothing() {
        #expect(BackupScope.excluded(dataFolder: data, suggestionsFolder: suggest).isEmpty)
    }

    @Test @MainActor func keepsOnThisDeviceWhatAndroidKeepsInItsEngineAndUiPreferences() {
        for key in ["startSizes", "ptbLastCheck", "ptbNewestVersion", "ptbDismissedVersion", "packageUiShown:my game"] {
            #expect(BackupScope.deviceOnly(key), "\(key)")
        }
        // Android's `settings`, which travels
        for key in AppSetting.all.map(\.key) + [AppSettings.gamesAwaitingDefaultsKey] {
            #expect(!BackupScope.deviceOnly(key), "\(key)")
        }
    }

    @Test @MainActor func aStartWithoutTheMarkerForgetsThisDevicesStateAndLeavesTheRest() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.set("{}", forKey: StartSizes.storedKey)
        defaults.set(Int64(1), forKey: PtbUpdateCheck.lastCheckKey)
        defaults.set(Int64(2), forKey: PtbUpdateCheck.newestVersionKey)
        defaults.set(Int64(3), forKey: PtbUpdateCheck.dismissedVersionKey)
        PackageInterfacePreferences(defaults: defaults).setShownAnyway(["gui"], profile: "My Game")
        defaults.set(false, forKey: "movementPad")
        defaults.set(["My Game"], forKey: AppSettings.gamesAwaitingDefaultsKey)
        try write("engine-session.json", "{}")
        try write("engine-stopped", "")
        try write("mudlet/Mudlet.ini", "[General]")
        try write("mudlet/credentials/profiles/My Game/encryption_key", "key")

        #expect(try BackupScope.forgetIfRestored(dataFolder: data, defaults: defaults))

        #expect(defaults.object(forKey: StartSizes.storedKey) == nil)
        #expect(defaults.object(forKey: PtbUpdateCheck.lastCheckKey) == nil)
        #expect(defaults.object(forKey: PtbUpdateCheck.newestVersionKey) == nil)
        #expect(defaults.object(forKey: PtbUpdateCheck.dismissedVersionKey) == nil)
        #expect(PackageInterfacePreferences(defaults: defaults).shownAnyway(profile: "My Game").isEmpty)
        #expect(defaults.object(forKey: "movementPad") as? Bool == false)
        #expect(defaults.stringArray(forKey: AppSettings.gamesAwaitingDefaultsKey) == ["My Game"])
        #expect(!exists("engine-session.json"))
        #expect(!exists("engine-stopped"))
        #expect(!exists("mudlet/credentials"), "a backup made before it was left out cannot bring a secret back")
        #expect(exists("mudlet/Mudlet.ini"))
        #expect(exists(BackupScope.markerName))
    }

    @Test func aFileThatWouldNotGoLeavesTheRestGoneAndTheMarkerUnwrittenToTryAgain() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        try write("engine-session.json", "{}")
        try write("engine-stopped", "")
        try write("mudlet/credentials/profiles/My Game/encryption_key", "key")
        let files = RefusingFileManager(refusing: "engine-stopped")

        #expect(throws: (any Error).self) {
            try BackupScope.forgetIfRestored(dataFolder: self.data, defaults: defaults, fileManager: files)
        }

        #expect(!exists("engine-session.json"))
        #expect(!exists("mudlet/credentials"), "a secret goes though another file would not")
        #expect(!exists(BackupScope.markerName), "the next start tries again")
    }

    @Test func aStartWithTheMarkerForgetsNothing() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        try write(BackupScope.markerName, "")
        try write("engine-session.json", "{}")
        defaults.set("{}", forKey: StartSizes.storedKey)

        #expect(try !BackupScope.forgetIfRestored(dataFolder: data, defaults: defaults))

        #expect(defaults.string(forKey: StartSizes.storedKey) == "{}")
        #expect(exists("engine-session.json"))
    }

    @Test func aFirstStartMakesTheDataFolderForTheMarker() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))

        #expect(try BackupScope.forgetIfRestored(dataFolder: data, defaults: defaults))
        #expect(try !BackupScope.forgetIfRestored(dataFolder: data, defaults: defaults))
    }

    private func write(_ path: String, _ text: String, in folder: URL? = nil) throws {
        let file = (folder ?? data).appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: data.appendingPathComponent(path).path)
    }

    private func relative(_ url: URL) -> String {
        String(url.resolvingSymlinksInPath().path.dropFirst(root.resolvingSymlinksInPath().path.count + 1))
    }
}

/// A FileManager that will not remove the file of the name given, as one held open or protected
private final class RefusingFileManager: FileManager, @unchecked Sendable {
    let refusing: String

    init(refusing: String) {
        self.refusing = refusing
        super.init()
    }

    override func removeItem(at url: URL) throws {
        if url.lastPathComponent == refusing { throw CocoaError(.fileWriteNoPermission) }
        try super.removeItem(at: url)
    }
}
