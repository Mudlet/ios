import Foundation

/// What of the engine's data (Qt's AppDataLocation) goes into the device's backups, as Android's `BackupScope`: the
/// profiles, Mudlet's settings and fonts, though only each profile's latest profile save and map; never the profiles'
/// secrets and sign-ins, their logs and replays, nor this device's engine state. Anything not named here is left out,
/// so a file added later does not travel until someone decides it should.
///
/// Android tells a cloud backup from a move to a new phone, and sends logs and older saves to the new phone alone. An
/// iPhone's backup is the same whether it goes to iCloud, to a computer or to a new iPhone, so each file is either in
/// all of them or in none, and Android's cloud rules, the stricter, apply. The app marks what is left out
/// (`URLResourceValues.isExcludedFromBackup`) through `mark`, as it starts and as it leaves the screen.
public enum BackupScope {
    private static let profiles = "mudlet/profiles/"
    private static let saveFolders: Set<String> = ["map", "current"]

    /// Whether the file or folder at path in the engine's data folder, its names joined by "/", goes into a backup.
    /// latest names the save Mudlet would load from a profile's `map` or `current` folder, given that folder's path
    /// (`latestSave`). A folder that is taken may still hold files that are not.
    public static func takes(_ path: String, isDirectory: Bool, latest: (_ folder: String) -> String?) -> Bool {
        let names = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if names.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) { return false }
        if path.hasPrefix(profiles) {
            let inProfile = Array(names.dropFirst(2))
            if inProfile.count == 1 { return isDirectory }
            if ProfileArchive.credential(inProfile[1], isDirectory: isDirectory && inProfile.count == 2) { return false }
            // profileReplayAndLogFilesPath: the logs and replays, which hold the game's text and what was typed
            if inProfile[1] == "log" { return false }
            // The dated saves Mudlet never prunes are rollback copies; Mudlet loads the newest
            if saveFolders.contains(inProfile[1]) {
                if inProfile.count == 2 { return isDirectory }
                return inProfile.count == 3 && inProfile[2] == latest(profiles + inProfile[0] + "/" + inProfile[1])
            }
            return true
        }
        // The rest of Mudlet's own folder, as a desktop player copies it to move computers: Mudlet.ini, the fonts
        return path == "mudlet" || path.hasPrefix("mudlet/")
    }

    /// The save Mudlet loads from folder, a profile's `map` or `current` folder: of its files (only `*.xml` in
    /// `current`, as Host::loadProfileSave reads), the last modified, a tie going to the first name, as QDir::Time sorts
    /// (TMap::restore); nil if it holds none.
    public static func latestSave(_ folder: URL) -> String? {
        let onlyXml = folder.lastPathComponent == "current"
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
        guard let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else {
            return nil
        }
        let saves = items.compactMap { item -> (name: String, modified: Date)? in
            guard let values = try? item.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                !onlyXml || item.pathExtension == "xml"
            else { return nil }
            return (item.lastPathComponent, values.contentModificationDate ?? .distantPast)
        }
        return saves.min { $0.modified != $1.modified ? $0.modified > $1.modified : $0.name < $1.name }?.name
    }

    /// Calls exclude with each file and folder under dataFolder and whether a backup leaves it out, going into a
    /// folder only where it is taken: a folder left out is left out whole, files added to it later too. Symbolic links
    /// are neither followed nor marked.
    public static func mark(_ dataFolder: URL, exclude: (URL, Bool) -> Void) {
        var latest: [String: String?] = [:]
        func latestIn(_ folder: String) -> String? {
            if let known = latest[folder] { return known }
            let found = latestSave(dataFolder.appendingPathComponent(folder))
            latest[folder] = found
            return found
        }
        func walk(_ folder: URL, _ prefix: String) {
            let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
            guard let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)
            else { return }
            for item in items {
                guard let values = try? item.resourceValues(forKeys: Set(keys)), values.isSymbolicLink != true else {
                    continue
                }
                let path = prefix + item.lastPathComponent
                let isDirectory = values.isDirectory == true
                let taken = takes(path, isDirectory: isDirectory, latest: latestIn)
                exclude(item, !taken)
                if isDirectory && taken { walk(item, path + "/") }
            }
        }
        walk(dataFolder, "")
    }
}
