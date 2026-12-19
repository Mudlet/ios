import Foundation
import ZIPFoundation

// A profile's backup and its move to and from desktop Mudlet: Android's data/ProfileArchive.kt. The names of the files
// and folders, and the limits, are desktop's and Android's, as the same archives go between them.

/// A profile as a `.zip` holding one folder of the profile's name, laid out as desktop Mudlet's
/// `<config>/profiles/<name>/`, so a player unzips it into desktop's profiles folder to open it there, and zips
/// desktop's folder to bring it here. Mudlet Web's "Import .zip" and "Export profiles" read and write the same layout.
public enum ProfileArchive {
    /// The profile's data items that hold a secret (desktop's `MudletApp::profileDataItemHoldsSecret()`), which an
    /// export leaves out. The engine keeps its credential store outside the profile's folder, so only a desktop
    /// profile's folder has one in it.
    public static let secrets: Set<String> = ["password", "irc_password"]

    /// What a desktop profile's folder holds of its owner's sign-ins besides the secrets when desktop's keychain is
    /// off: the credential store (`SecureStringUtils`'s `encryption_key` and `passwords/`, under its
    /// credentialFilesRoot, which is the profile's folder on desktop) and the GMCP sign-in record `reconnect`.
    private static let signIns: Set<String> = ["encryption_key", "reconnect"]
    private static let credentialStore = "passwords"

    /// Whether name, at the top of a profile's folder, is one of its owner's secrets or sign-ins, which no export,
    /// import, copy or backup takes. Case is ignored, as the file systems of a Mac and an iPhone ignore it.
    public static func credential(_ name: String, isDirectory: Bool) -> Bool {
        let name = name.lowercased()
        return isDirectory ? name == credentialStore : secrets.contains(name) || signIns.contains(name)
    }

    /// Where the engine keeps its profiles under its data folder (Qt's AppDataLocation), as on Android
    public static func profilesFolder(in dataFolder: URL) -> URL {
        dataFolder.appendingPathComponent("mudlet", isDirectory: true)
            .appendingPathComponent("profiles", isDirectory: true)
    }

    /// The folder of the profile name
    public static func folder(in dataFolder: URL, name: String) -> URL {
        profilesFolder(in: dataFolder).appendingPathComponent(name, isDirectory: true)
    }

    /// What an export of the profile name on date is called: `<name>-<yyyy-MM-dd>.zip`, the Gregorian day in timeZone
    /// whatever calendar the player uses, as desktop and Android name it
    public static func fileName(_ name: String, on date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        let parts = [(day.year, 4), (day.month, 2), (day.day, 2)].map { value, digits in
            let text = String(value ?? 0)
            return String(repeating: "0", count: max(0, digits - text.count)) + text
        }
        return "\(name)-\(parts.joined(separator: "-")).zip"
    }

    /// Writes folder as a new zip at archive, with all it holds but its owner's secrets and sign-ins at its top. Each
    /// file keeps its time, by which Mudlet picks the newest save and map. A link is left out rather than followed, as
    /// it could reach files that are not the profile's. On an error no archive is left. Returns the number of files
    /// written.
    @discardableResult
    public static func export(_ folder: URL, to archive: URL, timeZone: TimeZone = .current) throws -> Int {
        let files = FileManager.default
        guard isFolder(folder) else { throw noFolder(folder) }
        let zip = try Archive(url: archive, accessMode: .create)
        var written = 0
        func add(_ directory: URL, _ path: String, top: Bool) throws {
            try zip.addEntry(
                with: path + "/", type: .directory, uncompressedSize: Int64(0),
                modificationDate: wallClock(modified(directory), timeZone),
                provider: { _, _ in Data() })
            let children = try files.contentsOfDirectory(atPath: directory.path)
                .sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
            for name in children {
                let child = directory.appendingPathComponent(name)
                let type = try kind(of: child)
                if top && credential(name, isDirectory: type == .typeDirectory) { continue }
                if type == .typeDirectory {
                    try add(child, "\(path)/\(name)", top: false)
                } else if type == .typeRegular {
                    try addFile(child, as: "\(path)/\(name)", to: zip, timeZone: timeZone)
                    written += 1
                }
            }
        }
        do {
            try add(folder, folder.lastPathComponent, top: true)
        } catch {
            try? files.removeItem(at: archive)
            throw error
        }
        return written
    }

    private static func addFile(_ file: URL, as path: String, to zip: Archive, timeZone: TimeZone) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        try zip.addEntry(
            with: path, type: .file, uncompressedSize: size,
            modificationDate: wallClock(attributes[.modificationDate] as? Date ?? Date(), timeZone),
            compressionMethod: .deflate,
            provider: { position, chunk in try read(handle, at: position, count: chunk) })
    }

    /// count bytes of handle from position; throws if the file has fewer, as one that shrank while it was read,
    /// which ZIPFoundation would otherwise write as an entry shorter than its header says
    static func read(_ handle: FileHandle, at position: Int64, count: Int) throws -> Data {
        try handle.seek(toOffset: UInt64(position))
        let data = try handle.read(upToCount: count) ?? Data()
        guard data.count == count else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }

    /// Why an archive was refused: each is the archive's own fault, where a file system error is thrown
    public enum Refusal: Sendable, Hashable {
        case notAZip, unreadableName, notOneFolder, severalFolders, unsafePath, noSave, tooLarge
    }

    /// What unpack made of an archive
    public enum Unpacked: Sendable, Hashable {
        /// The profile's folder, unpacked in the staging folder, under the name the archive gave it
        case folder(URL)
        case refused(Refusal, detail: String)
    }

    /// What an archive holds, as check finds it: the profile folder's name, and the files and bytes it unpacks to
    public struct Contents: Sendable, Hashable {
        public var name: String
        public var files: Int
        public var bytes: Int64

        public init(name: String, files: Int, bytes: Int64) {
            self.name = name
            self.files = files
            self.bytes = bytes
        }
    }

    /// What check made of an archive
    public enum Checked: Sendable, Hashable {
        case profile(Contents)
        case refused(Refusal, detail: String)
    }

    /// The most an import unpacks, against a zip bomb: counted in the bytes written, not the sizes the entries claim
    public static let maxBytes: Int64 = 2 * 1024 * 1024 * 1024
    public static let maxEntries = 50_000

    /// Unpacks archive into staging, a new folder of its own outside the engine's, checking each entry as it comes:
    /// one folder holds everything, no path leaves it, it has a `current/` save, and it stays within maxBytes and
    /// maxEntries. On a refusal or an error nothing is left in staging. The profile's secrets and sign-ins are left
    /// out, as an export leaves them, so a desktop profile's password files do not come with it. Each file takes the
    /// entry's time, as an unzip does, so Mudlet loads the save and map that were newest where the zip was made rather
    /// than the last ones written.
    public static func unpack(
        _ archive: URL, into staging: URL, maxBytes: Int64 = maxBytes, maxEntries: Int = maxEntries,
        timeZone: TimeZone = .current
    ) throws -> Unpacked {
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let checked: Checked
        do {
            checked = try read(archive, into: staging, maxBytes: maxBytes, maxEntries: maxEntries, timeZone: timeZone)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
        switch checked {
        case .refused(let refusal, let detail):
            try? FileManager.default.removeItem(at: staging)
            return .refused(refusal, detail: detail)
        case .profile(let contents):
            return .folder(staging.appendingPathComponent(contents.name, isDirectory: true))
        }
    }

    /// Reads archive through, making each of unpack's checks, and says what it holds, writing nothing
    public static func check(_ archive: URL, maxBytes: Int64 = maxBytes, maxEntries: Int = maxEntries) throws
        -> Checked
    {
        try read(archive, into: nil, maxBytes: maxBytes, maxEntries: maxEntries, timeZone: .current)
    }

    // Thrown from inside an entry's extraction to stop it with a refusal
    private struct Stop: Error {
        let refusal: Refusal
        let detail: String
    }

    // A file system error from inside an entry's extraction, which is no fault of the archive's
    private struct WriteFailed: Error {
        let error: any Error
    }

    private static func read(
        _ archive: URL, into staging: URL?, maxBytes: Int64, maxEntries: Int, timeZone: TimeZone
    ) throws -> Checked {
        let zip: Archive
        do {
            zip = try Archive(url: archive, accessMode: .read)
        } catch let error as Archive.ArchiveError {
            return .refused(.notAZip, detail: "\(error)")
        }
        do {
            return try walk(zip, into: staging, maxBytes: maxBytes, maxEntries: maxEntries, timeZone: timeZone)
        } catch let stop as Stop {
            return .refused(stop.refusal, detail: stop.detail)
        }
    }

    // Writes the entries into staging, or only reads them while it is nil
    private static func walk(
        _ zip: Archive, into staging: URL?, maxBytes: Int64, maxEntries: Int, timeZone: TimeZone
    ) throws -> Checked {
        let files = FileManager.default
        let root = staging?.resolvingSymlinksInPath().standardizedFileURL
        var top: String?
        var entries = 0
        var fileCount = 0
        var bytes: Int64 = 0
        var hasSave = false
        var seen = Set<String>()
        // Lower case, as seen: a path can be a file or a folder, not both
        var filePaths = Set<String>()
        var folderPaths = Set<String>()
        var read: UInt64 = 0
        for entry in zip {
            read += 1
            // Android reads every name as UTF-8, where ZIPFoundation would take code page 437 for one not marked as
            // UTF-8, and so read any bytes as some name. Latin-1 reads any bytes, so it says whether there were any.
            let name = entry.path(using: .utf8)
            let raw = entry.path(using: .isoLatin1)
            if name.isEmpty && !raw.isEmpty { return .refused(.unreadableName, detail: raw) }
            // By scalar, not Character: a slash joined to a character beside it is one Character, where the file
            // system still splits there. Some archivers mark a folder by its attributes alone.
            let scalars = name.unicodeScalars
            let isDirectory = scalars.last == "/" || entry.type == .directory
            var trimmed = Substring.UnicodeScalarView(scalars)
            while trimmed.last == "/" { trimmed = trimmed.dropLast() }
            let segments = trimmed.split(separator: "/", omittingEmptySubsequences: false).map { String($0) }
            // macOS's Archive Utility adds its resource forks beside the folder
            if segments[0] == "__MACOSX" { continue }
            entries += 1
            if entries > maxEntries { return .refused(.tooLarge, detail: "more than \(maxEntries) files") }
            let unsafe =
                scalars.first == "/" || scalars.contains { $0 == "\\" || $0.value < 0x20 }
                || segments.contains { $0.isEmpty || $0 == "." || $0 == ".." }
            if unsafe { return .refused(.unsafePath, detail: name) }
            if top == nil { top = segments[0] }
            if segments.count == 1 && !isDirectory { return .refused(.notOneFolder, detail: name) }
            if segments[0] != top { return .refused(.severalFolders, detail: name) }
            if segments.count >= 2 && credential(segments[1], isDirectory: isDirectory || segments.count > 2) {
                continue
            }
            // As an export leaves a link out; written, it would be a file holding the path it leads to
            if entry.type == .symlink { continue }
            let path = segments.joined(separator: "/")
            let folders = segments.indices.dropLast().map { segments[...$0].joined(separator: "/").lowercased() }
            let lowered = path.lowercased()
            let clash =
                folders.contains { filePaths.contains($0) }
                || (isDirectory ? filePaths.contains(lowered) : folderPaths.contains(lowered))
            if clash { return .refused(.unsafePath, detail: name) }
            folderPaths.formUnion(folders)
            if isDirectory { folderPaths.insert(lowered) } else { filePaths.insert(lowered) }
            var target: URL?
            if let root {
                let resolved = root.appendingPathComponent(path).resolvingSymlinksInPath().standardizedFileURL
                // By scalar, as a combining mark after the slash would make it another Character
                guard resolved.path.unicodeScalars.starts(with: (root.path + "/").unicodeScalars) else {
                    return .refused(.unsafePath, detail: name)
                }
                target = resolved
            }
            // Two names that differ only in case are one file on a Mac or an iPhone
            if !seen.insert(path.lowercased()).inserted { return .refused(.unsafePath, detail: name) }
            if isDirectory {
                if let target { try files.createDirectory(at: target, withIntermediateDirectories: true) }
                continue
            }
            let last = segments[segments.count - 1]
            if segments.count == 3 && segments[1] == "current" && last.lowercased().hasSuffix(".xml") { hasSave = true }
            fileCount += 1
            var out: FileHandle?
            if let target {
                try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard files.createFile(atPath: target.path, contents: nil) else {
                    throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: target.path])
                }
                out = try FileHandle(forWritingTo: target)
            }
            defer { try? out?.close() }
            // Extracted by the chunk, so a bomb is stopped by what it unpacks to, before it is all written
            let checksum: CRC32
            do {
                checksum = try zip.extract(entry) { chunk in
                    bytes += Int64(chunk.count)
                    if bytes > maxBytes { throw Stop(refusal: .tooLarge, detail: "more than \(maxBytes) bytes") }
                    do { try out?.write(contentsOf: chunk) } catch { throw WriteFailed(error: error) }
                }
            } catch let stop as Stop {
                throw stop
            } catch let failed as WriteFailed {
                throw failed.error
            } catch {
                // ZIPFoundation's errors for an entry it cannot read, compressed or stored as no zip has it
                return .refused(.notAZip, detail: "\(name): \(error)")
            }
            // ZIPFoundation checks an entry's checksum only where it writes the file itself
            if checksum != entry.checksum { return .refused(.notAZip, detail: "\(name): its checksum does not match") }
            // ZIPFoundation reads a DOS time as UTC; it is the wall clock where the zip was made (wallClock)
            if let target, let clock = entry.fileAttributes[.modificationDate] as? Date {
                let time = moment(clock, timeZone)
                try out?.close()
                out = nil
                try files.setAttributes([.modificationDate: time], ofItemAtPath: target.path)
            }
        }
        // ZIPFoundation ends the entries at the first it cannot read, as if the archive ended there
        let listed = try declaredEntries(zip.url)
        if listed != read {
            return .refused(.notAZip, detail: "\(read) of the \(listed.map(String.init) ?? "?") entries it lists")
        }
        guard let top else { return .refused(.notAZip, detail: "no files in it") }
        guard hasSave else { return .refused(.noSave, detail: "\(top)/current/") }
        return .profile(Contents(name: top, files: fileCount, bytes: bytes))
    }

    /// How many entries the archive at url lists, found as ZIPFoundation finds them: in the last end of central
    /// directory record, or the ZIP64 record just before its locator, where there is one. Nil for no record.
    static func declaredEntries(_ url: URL) throws -> UInt64? {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let length = try handle.seekToEnd()
        func bytes(at offset: UInt64, _ count: Int) throws -> Data? {
            guard offset <= length, UInt64(count) <= length - offset else { return nil }
            try handle.seek(toOffset: offset)
            let data = try handle.read(upToCount: count) ?? Data()
            return data.count == count ? Data(data) : nil
        }
        func number(_ data: Data, at offset: Int, size: Int) -> UInt64 {
            (0..<size).reduce(0) { $0 | UInt64(data[offset + $1]) << (8 * $1) }
        }
        let recordSize: UInt64 = 22
        guard length >= recordSize else { return nil }
        let signature = Data([0x50, 0x4B, 0x05, 0x06])
        // Backwards by the chunk, each overlapping the one after it by a signature's length less one
        var end = length - recordSize + 4
        var found: UInt64?
        while found == nil {
            let start = end > 65_536 ? end - 65_536 : 0
            guard let chunk = try bytes(at: start, Int(end - start)) else { return nil }
            if let at = chunk.range(of: signature, options: .backwards) {
                found = start + UInt64(at.lowerBound)
            } else if start == 0 {
                return nil
            } else {
                end = start + 3
            }
        }
        guard let found, let record = try bytes(at: found, Int(recordSize)) else { return nil }
        let locatorSize: UInt64 = 20
        let zip64Size: UInt64 = 56
        if found > locatorSize + zip64Size,
            let locator = try bytes(at: found - locatorSize, Int(locatorSize)),
            number(locator, at: 0, size: 4) == 0x0706_4B50,
            let zip64 = try bytes(at: found - locatorSize - zip64Size, Int(zip64Size)),
            number(zip64, at: 0, size: 4) == 0x0606_4B50
        {
            return number(zip64, at: 32, size: 8)
        }
        return number(record, at: 10, size: 2)
    }

    /// Whether name is one Mudlet makes a profile folder of (`Profile.newNameProblem`): the letters A to Z, digits,
    /// spaces and `. _ ( ) - # &`, no space at either end, and neither `.` nor `..` in it
    public static func usableName(_ name: String) -> Bool {
        Profile.newNameProblem(name).isEmpty
    }

    /// The one of names that is name, ignoring case as Mudlet matches profile names; nil for none
    public static func taken(_ names: some Sequence<String>, _ name: String) -> String? {
        names.first { $0.compare(name, options: .caseInsensitive) == .orderedSame }
    }

    /// A name for a copy of name that none of names is, as desktop's connection dialog makes one for its Copy: a last
    /// digit counted up, else 1, 2, ... after it
    public static func freeName(_ names: some Sequence<String>, _ name: String) -> String {
        let names = Array(names)
        var i = 1
        while true {
            let candidate =
                if let last = name.last?.wholeNumberValue { "\(name.dropLast())\(last + i)" } else { "\(name)\(i)" }
            if taken(names, candidate) == nil { return candidate }
            i += 1
        }
    }

    /// Moves an unpacked folder into profilesFolder as the profile name; refused, with
    /// `CocoaError.fileWriteFileExists`, if it is taken, and `fileWriteInvalidFileName` if it is no `usableName`
    public static func install(_ folder: URL, into profilesFolder: URL, as name: String) throws {
        // Here, where the move is, as a name with a path in it would put the profile outside the profiles folder
        guard usableName(name) else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [NSFilePathErrorKey: name])
        }
        let files = FileManager.default
        let existing = (try? files.contentsOfDirectory(atPath: profilesFolder.path)) ?? []
        if let taken = taken(existing, name) {
            throw CocoaError(
                .fileWriteFileExists,
                userInfo: [NSFilePathErrorKey: profilesFolder.appendingPathComponent(taken).path])
        }
        try files.createDirectory(at: profilesFolder, withIntermediateDirectories: true)
        try files.moveItem(at: folder, to: profilesFolder.appendingPathComponent(name, isDirectory: true))
    }

    /// The type of the item at url, a link itself rather than what it leads to
    static func kind(of url: URL) throws -> FileAttributeType? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
    }

    /// Whether there is a folder at url, or a link to one
    static func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// date as a zip holds it: the wall clock in timeZone, as desktop's unzip and Android's ZipEntry read a DOS time,
    /// where ZIPFoundation writes and reads it as UTC
    static func wallClock(_ date: Date, _ timeZone: TimeZone) -> Date {
        date + TimeInterval(timeZone.secondsFromGMT(for: date))
    }

    /// The moment a zip's wall clock, as ZIPFoundation reads it, was in timeZone: by the zone's own calendar, as the
    /// offset at the wall clock read as UTC is another moment's, an hour out by a change of the clocks. The hour the
    /// clocks go back holds each wall clock twice, and the first is taken, as a DOS time cannot say which it was for
    /// desktop's unzip and Android's either; one in the hour they skip is put in order in the second before the change.
    static func moment(_ wallClock: Date, _ timeZone: TimeZone) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        let fields: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        let parts = utc.dateComponents(fields, from: wallClock)
        guard let moment = local.date(from: parts) else {
            return wallClock - TimeInterval(timeZone.secondsFromGMT(for: wallClock))
        }
        // A wall clock in the hour the clocks skip, from a zip made where they did not, has no moment of its own:
        // any offset puts it among times on one side of the change. It is squeezed into the last two seconds before the
        // change, in order, so it stays after every DOS time before the change (two seconds apart) and before it. An
        // export writes them all as one DOS time again, as no clock here could have written them.
        if local.dateComponents(fields, from: moment) != parts {
            // The change whose gap holds the wall clock, among those two days either side, as a zone can skip a whole
            // day (Samoa's 30 December 2011) and a calendar can resolve a skipped time either side of it
            var from = moment - 2 * 86_400
            while let change = timeZone.nextDaylightSavingTimeTransition(after: from), change <= moment + 2 * 86_400 {
                let old = timeZone.secondsFromGMT(for: change - 1)
                let skip = TimeInterval(timeZone.secondsFromGMT(for: change) - old)
                let into = wallClock.timeIntervalSince(change + TimeInterval(old))
                if skip > 0 && into >= 0 && into < skip {
                    // A millisecond for each two-second DOS time, as Qt sorts file times by the millisecond, in the
                    // two seconds after the last DOS time before the change; spread thinner for a gap over 66 minutes
                    let slots = (skip / 2).rounded(.up)
                    let millisecond = 1 + ((into / 2).rounded(.down) * min(1, 1998 / slots)).rounded(.down)
                    // Mid-millisecond, so a time cut to the millisecond, as Qt's is, falls in it
                    return change - 2 + (millisecond + 0.5) / 1000
                }
                from = change
            }
        }
        return moment
    }

    static func modified(_ url: URL) throws -> Date {
        try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date ?? Date()
    }

    static func noFolder(_ folder: URL) -> CocoaError {
        CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: folder.path])
    }
}
