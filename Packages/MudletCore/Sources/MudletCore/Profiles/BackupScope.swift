import Foundation

/// What of the app's data iOS's backups and a move to a new phone take, as Android's `BackupScope` decides for its own:
/// the profiles, Mudlet's settings, the pinned commands and the app's settings go; the logs and command suggestions,
/// which hold the game's text and what the player typed, the profiles' secrets and sign-ins, and this device's engine
/// state go nowhere. iOS takes the whole of the app's Library and Documents unless a file is marked, so this names
/// what is marked (`excluded`), and what of `UserDefaults`, which iOS takes whole, the app forgets after a restore
/// (`deviceOnly`, `forgetIfRestored`). `docs/architecture.md`, "Backup and moving to a new phone".
public enum BackupScope {
    /// The file in the data folder whose absence tells the app it starts on data a backup or a new phone brought, or on
    /// none: it is itself left out of every backup
    public static let markerName = "on-this-device"

    /// The engine's state files in its data folder (`Engine/host/MudletEngine.cpp`): what it reopens, and that the
    /// player stopped it
    public static let engineStateNames = ["engine-session.json", "engine-stopped"]

    /// The `UserDefaults` keys that are this device's alone: Android keeps them in its SharedPreferences `engine` and
    /// `ui`, which go nowhere. What else it keeps there, the player's own choices and what they have seen, goes here
    /// (`docs/divergences.md`, "A new phone keeps the games hidden and what else the player chose")
    public static let deviceOnlyKeys: Set<String> = [
        StartSizes.storedKey,
        PtbUpdateCheck.lastCheckKey, PtbUpdateCheck.newestVersionKey, PtbUpdateCheck.dismissedVersionKey,
        GameNotificationNames.declinedKey,
        AppRuns.runKey, AppRuns.bootKey, AppRuns.stoppedAnsweredKey,
    ]

    /// The beginnings of the device-only keys kept for each profile
    public static let deviceOnlyKeyPrefixes = [PackageInterfacePreferences.key(profile: "")]

    // profileReplayAndLogFilesPath: the logs and replays
    private static let logFolder = "log"

    // MudletApp::credentialFilesRoot() in Mudlet's folder: its credential store, the key with what it encrypts. A root
    // the app chooses keeps its passwords there off Android (chosenRootKeepsPasswords), not in QtKeychain
    private static let credentialsFolder = "credentials"

    /// Whether the `UserDefaults` key is this device's alone. Any other the app keeps travels, as Android's `settings`.
    public static func deviceOnly(_ key: String) -> Bool {
        deviceOnlyKeys.contains(key) || deviceOnlyKeyPrefixes.contains { key.hasPrefix($0) }
    }

    /// What is there of what no backup takes: in the engine's `dataFolder` (Qt's AppDataLocation), the marker, the
    /// engine's state, Mudlet's credential store and each profile's logs, secrets and sign-ins; in `suggestionsFolder`,
    /// the suggestions' own, everything but the pinned commands (`*.pins`, and `*.pins.tmp` as one is saved).
    public static func excluded(dataFolder: URL, suggestionsFolder: URL, fileManager: FileManager = .default) -> [URL] {
        let profilesFolder = ProfileArchive.profilesFolder(in: dataFolder)
        var urls = ([markerName] + engineStateNames).map { dataFolder.appendingPathComponent($0) }
            + [credentials(in: dataFolder)]
        urls = urls.filter { fileManager.fileExists(atPath: $0.path) }
        let profiles = items(in: profilesFolder, fileManager)
        for profile in profiles where isDirectory(profile) {
            urls += items(in: profile, fileManager).filter {
                $0.lastPathComponent == logFolder
                    || ProfileArchive.credential($0.lastPathComponent, isDirectory: isDirectory($0))
            }
        }
        // A pins save's temporary file too travels: rename(2) carries its mark onto the pinned commands
        urls += items(in: suggestionsFolder, fileManager).filter { url in
            let name = url.lastPathComponent
            return isDirectory(url) || !(name.hasSuffix(".pins") || name.hasSuffix(".pins.tmp"))
        }
        return urls
    }

    /// Forgets what is this device's alone, and Mudlet's credential store, which a backup made without its mark could
    /// bring, when the marker is missing, as after a restore from a backup, on a new phone, or at a first start, then
    /// writes the marker, marked as no backup's; true when it was missing. To run before the engine starts and before
    /// anything reads the device-only keys.
    @discardableResult
    public static func forgetIfRestored(dataFolder: URL, defaults: UserDefaults, fileManager: FileManager = .default)
        throws -> Bool
    {
        let marker = dataFolder.appendingPathComponent(markerName)
        if fileManager.fileExists(atPath: marker.path) { return false }
        for key in defaults.dictionaryRepresentation().keys where deviceOnly(key) {
            defaults.removeObject(forKey: key)
        }
        for file in engineStateNames.map({ dataFolder.appendingPathComponent($0) }) + [credentials(in: dataFolder)]
        where fileManager.fileExists(atPath: file.path) {
            try fileManager.removeItem(at: file)
        }
        try fileManager.createDirectory(at: dataFolder, withIntermediateDirectories: true)
        try Data().write(to: marker)
        // Marked at once: a marker in a backup would keep a phone restored from it from forgetting
        #if canImport(Darwin)
            try excludeFromBackup(marker)
        #endif
        return true
    }

    #if canImport(Darwin)
        /// Marks `excluded`'s files and folders as no backup's. The mark is the file's, and a file replaced by a new
        /// one, as the engine and the suggestions save theirs, loses it, so the app marks them again at each start and
        /// each time it leaves the screen. Throws the first failure, once it has marked the rest.
        public static func markExcluded(dataFolder: URL, suggestionsFolder: URL) throws {
            var failure: (any Error)?
            for url in excluded(dataFolder: dataFolder, suggestionsFolder: suggestionsFolder) {
                // The engine may replace or remove one of its files as this runs
                do { try excludeFromBackup(url) } catch { failure = failure ?? error }
            }
            if let failure { throw failure }
        }

        private static func excludeFromBackup(_ url: URL) throws {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var url = url
            try url.setResourceValues(values)
        }
    #endif

    private static func credentials(in dataFolder: URL) -> URL {
        ProfileArchive.profilesFolder(in: dataFolder).deletingLastPathComponent()
            .appendingPathComponent(credentialsFolder)
    }

    private static func items(in folder: URL, _ fileManager: FileManager) -> [URL] {
        (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }
}
