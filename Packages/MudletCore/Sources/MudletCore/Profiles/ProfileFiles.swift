import Foundation

/// What the profile editor's Copy and Export and the profile list's Import do to the engine's files, apart from their
/// screens: Android's `ui/profiles/ProfileCopy.kt`, `ProfileExport.kt` and `ProfileImport.kt`. A copy or an import is
/// made in a staging folder under `scratch`, away from the engine's profiles, then moved in whole, so the engine never
/// lists half a profile.
public struct ProfileFiles: Sendable {
    /// The engine's data folder, Qt's AppDataLocation, which holds `mudlet/profiles/`
    public let dataFolder: URL
    /// A folder of the app's that the system may empty while the app is not running, as the caches folder
    public let scratch: URL

    public init(dataFolder: URL, scratch: URL) {
        self.dataFolder = dataFolder
        self.scratch = scratch
    }

    public var profilesFolder: URL { ProfileArchive.profilesFolder(in: dataFolder) }

    /// The folders in the profiles folder: the engine lists one it did not make only when asked again, so a name is
    /// checked against these too. None before the engine has made the profiles folder; throws if it cannot be read,
    /// as an unreadable folder would look empty and every name in it free.
    public func folderNames() throws -> [String] {
        guard FileManager.default.fileExists(atPath: profilesFolder.path) else { return [] }
        let names = try FileManager.default.contentsOfDirectory(atPath: profilesFolder.path)
        return names.filter { ProfileArchive.isFolder(profilesFolder.appendingPathComponent($0)) }.sorted()
    }

    /// Desktop's two copies: Copy, of all the profile holds, and "Copy settings only"
    public enum CopyKind: Sendable, Hashable {
        case whole, settingsOnly
    }

    /// A copy made as the profile `name`. `unreadableSettings`: of a copy of the settings, why the profile's newest
    /// save could not be read, so the copy has its connection details alone.
    public struct Copied: Sendable, Hashable {
        public let name: String
        public let unreadableSettings: String?
    }

    /// Why a copy or an import was not made under the name asked for
    public enum NameProblem: Error, Sendable, Hashable {
        /// Not a name Mudlet makes a profile folder of (`ProfileArchive.usableName`)
        case unusable
        /// A profile has it, in any case: the name it has
        case taken(String)
    }

    /// Copies the profile `source` as the new profile `name`. A copy cut short leaves nothing among the profiles.
    public func copy(_ source: String, as name: String, kind: CopyKind) throws -> Copied {
        // The dialog lets no other name through; one with a path in it would be written outside the profiles
        guard ProfileArchive.usableName(name) else { throw NameProblem.unusable }
        let root = scratch.appendingPathComponent("profile-copy", isDirectory: true)
        let files = FileManager.default
        try? files.removeItem(at: root)
        defer { try? files.removeItem(at: root) }
        let copy = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
        try files.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        let from = ProfileArchive.folder(in: dataFolder, name: source)
        var unreadable: String?
        switch kind {
        case .whole:
            try ProfileFolderCopy.whole(from, to: copy)
        case .settingsOnly:
            if case .unreadable(let why) = try ProfileFolderCopy.settingsOnly(from, to: copy) { unreadable = why }
        }
        try install(copy, as: name)
        return Copied(name: name, unreadableSettings: unreadable)
    }

    /// Writes the profile `name` as a `.zip` desktop can open, named for `date`, in a folder of its own under
    /// scratch, for the player to share or save; an earlier export's file is removed first. Returns the file.
    public func export(_ name: String, on date: Date, timeZone: TimeZone = .current) throws -> URL {
        let root = scratch.appendingPathComponent("profile-export", isDirectory: true)
        let files = FileManager.default
        try? files.removeItem(at: root)
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let archive = folder.appendingPathComponent(ProfileArchive.fileName(name, on: date, timeZone: timeZone))
        do {
            try ProfileArchive.export(ProfileArchive.folder(in: dataFolder, name: name), to: archive)
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
        return archive
    }

    private var importRoot: URL { scratch.appendingPathComponent("profile-import", isDirectory: true) }

    /// Unpacks the archive into a new staging folder, after clearing any an earlier import left behind
    public func unpack(_ archive: URL) throws -> ProfileArchive.Unpacked {
        try? FileManager.default.removeItem(at: importRoot)
        return try ProfileArchive.unpack(archive, into: importRoot.appendingPathComponent(UUID().uuidString))
    }

    /// Adds the folder unpack or copy made as the profile `name`; the staging folder it is in goes either way
    public func install(_ folder: URL, as name: String) throws {
        defer { discard(folder) }
        guard ProfileArchive.usableName(name) else { throw NameProblem.unusable }
        do {
            try ProfileArchive.install(folder, into: profilesFolder, as: name)
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
            let path = error.userInfo[NSFilePathErrorKey] as? String ?? name
            throw NameProblem.taken(URL(fileURLWithPath: path).lastPathComponent)
        }
    }

    /// Removes an unpacked folder the player did not import, with the staging folder it is in
    public func discard(_ folder: URL) {
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
    }

    /// The name an import dialog offers for a profile the archive calls `archived`: its own while no profile has it,
    /// else a free one made from it as desktop's Copy makes one, and none when Mudlet would not take it
    public static func importName(_ archived: String, taken names: [String]) -> String {
        if !ProfileArchive.usableName(archived) { return "" }
        if ProfileArchive.taken(names, archived) == nil { return archived }
        return ProfileArchive.freeName(names, archived)
    }

    /// What is wrong with `name` for a new profile among `names`, nil for nothing
    public static func nameProblem(_ name: String, among names: [String]) -> NameProblem? {
        if let taken = ProfileArchive.taken(names, name) { return .taken(taken) }
        return ProfileArchive.usableName(name) ? nil : .unusable
    }
}
