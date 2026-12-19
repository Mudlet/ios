import Foundation
import Testing
import ZIPFoundation

@testable import MudletCore

// A profile's archive, to and from desktop Mudlet: Android's ProfileArchiveTest
@Suite final class ProfileArchiveTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("profile-archive-\(UUID().uuidString)", isDirectory: true)
    private var staging: URL { root.appendingPathComponent("staging", isDirectory: true) }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func holdsOneFolderOfTheProfilesNameLaidOutAsDesktopsWithItsSecretsLeftOut() throws {
        let folder = try profile("My Game")
        let map = Data((0..<300_000).map { UInt8($0 % 251) })
        try write(folder, "current/2026-11-17#10-00-00.xml", "<MudletPackage/>")
        try write(folder, "map/2026-11-17#10-00-00map.dat", map)
        try write(folder, "url", "game.example")
        try write(folder, "password", "hunter2")
        try write(folder, "irc_password", "irc secret")
        // Desktop's credential store and GMCP sign-in record, in its profile folder when its keychain is off
        try write(folder, "encryption_key", Data(count: 32))
        try write(folder, "passwords/character_password.dat", Data([1]))
        try write(folder, "reconnect", "{}")
        // Only the profile's own data items are secrets: a package's file of the same name is the package's
        try write(folder, "mypackage/password", "a package's")
        try FileManager.default.createDirectory(
            at: folder.appendingPathComponent("log"), withIntermediateDirectories: true)

        let entries = try export(folder)

        #expect(
            entries.map(\.name) == [
                "My Game/",
                "My Game/current/",
                "My Game/current/2026-11-17#10-00-00.xml",
                "My Game/log/",
                "My Game/map/",
                "My Game/map/2026-11-17#10-00-00map.dat",
                "My Game/mypackage/",
                "My Game/mypackage/password",
                "My Game/url",
            ])
        #expect(entries.first { $0.name == "My Game/map/2026-11-17#10-00-00map.dat" }?.data == map)
        #expect(entries.first { $0.name == "My Game/url" }?.data == Data("game.example".utf8))
    }

    @Test func leavesOutALinkRatherThanFollowingItOutOfTheFolder() throws {
        let folder = try profile("Linked")
        let outside = root.appendingPathComponent("outside")
        try write(outside, "private.txt", "not the profile's")
        try write(folder, "current/a.xml", "<MudletPackage/>")
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("escape"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("current/b.xml"),
            withDestinationURL: outside.appendingPathComponent("private.txt"))

        #expect(try export(folder).map(\.name) == ["Linked/", "Linked/current/", "Linked/current/a.xml"])
    }

    @Test func countsTheFilesWritten() throws {
        let folder = try profile("Counted")
        try write(folder, "current/a.xml", Data([1]))
        try write(folder, "url", Data([2]))
        try write(folder, "password", Data([3]))
        #expect(try ProfileArchive.export(folder, to: root.appendingPathComponent("Counted.zip")) == 2)
    }

    @Test func refusesAProfileWithNoFolderAndLeavesNoArchive() throws {
        let archive = root.appendingPathComponent("Missing.zip")
        let error = #expect(throws: CocoaError.self) {
            try ProfileArchive.export(self.root.appendingPathComponent("profiles/Missing"), to: archive)
        }
        #expect(error?.code == .fileNoSuchFile)
        #expect(!FileManager.default.fileExists(atPath: archive.path))
    }

    @Test func findsTheProfileWhereTheEngineKeepsIt() throws {
        #expect(
            ProfileArchive.folder(in: root, name: "Achaea").standardizedFileURL
                == root.appendingPathComponent("mudlet/profiles/Achaea", isDirectory: true).standardizedFileURL)
        let utc = try #require(TimeZone(identifier: "UTC"))
        let day = try #require(
            Calendar(identifier: .gregorian).date(
                from: DateComponents(timeZone: utc, year: 2026, month: 11, day: 7, hour: 23)))
        #expect(ProfileArchive.fileName("Achaea", on: day, timeZone: utc) == "Achaea-2026-11-07.zip")
        // The day where the player is, by the Gregorian calendar whatever theirs is
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        #expect(ProfileArchive.fileName("Achaea", on: day, timeZone: tokyo) == "Achaea-2026-11-08.zip")
    }

    @Test func refusesAFileThatReadsShorterThanItsSize() throws {
        let folder = try profile("Short")
        try write(folder, "a", "0123456789")
        let handle = try FileHandle(forReadingFrom: folder.appendingPathComponent("a"))
        defer { try? handle.close() }
        #expect(try ProfileArchive.read(handle, at: 2, count: 4) == Data("2345".utf8))
        #expect(throws: CocoaError.self) { try ProfileArchive.read(handle, at: 5, count: 10) }
    }

    @Test func throwsForAnArchiveThatCannotBeOpenedRatherThanCallingItNoZip() throws {
        let missing = root.appendingPathComponent("missing.zip")
        #expect(throws: (any Error).self) { try ProfileArchive.unpack(missing, into: self.staging) }
        #expect(throws: (any Error).self) { try ProfileArchive.check(missing) }
        #expect(tree(staging).isEmpty)
    }

    // Mudlet loads only the saves directly in current/
    @Test func aSaveInAFolderInsideCurrentIsNoSave() throws {
        try expectRefused(.noSave, zip(("P/current/old/a.xml", "x")))
    }

    // A profile's folder on a Mac or an iPhone takes names whatever their case, so a secret does too
    @Test func leavesOutSecretsWhateverTheirCase() throws {
        let unpacked = try unpacked(
            unpack(zip(("P/current/a.xml", "x"), ("P/Password", "hunter2"), ("P/PASSWORDS/x.dat", "sealed"))))
        #expect(tree(unpacked) == ["current/", "current/a.xml"])
        #expect(ProfileArchive.credential("IRC_Password", isDirectory: false))

        let folder = try profile("Cased")
        try write(folder, "current/a.xml", "<MudletPackage/>")
        try write(folder, "Reconnect", "{}")
        #expect(try export(folder).map(\.name) == ["Cased/", "Cased/current/", "Cased/current/a.xml"])
    }

    @Test func refusesTwoEntriesThatDifferOnlyInCase() throws {
        try expectRefused(.unsafePath, zip(("P/current/a.xml", "1"), ("P/Current/a.xml", "2")))
    }

    // Some archivers mark a folder by its attributes alone, with no slash at the end of its name
    @Test func takesAFolderMarkedOnlyByItsAttributes() throws {
        let archive = try Archive(accessMode: .create)
        try archive.addEntry(with: "P/map", type: .directory, uncompressedSize: Int64(0), provider: { _, _ in Data() })
        let save = Data("x".utf8)
        try archive.addEntry(
            with: "P/current/a.xml", type: .file, uncompressedSize: Int64(save.count),
            provider: { position, size in save.subdata(in: Int(position)..<Int(position) + size) })
        let unpacked = try unpacked(unpack(try #require(archive.data)))
        #expect(tree(unpacked) == ["current/", "current/a.xml", "map/"])
    }

    @Test func unpacksWhatItExportsLessTheSecrets() throws {
        let folder = try profile("Round Trip")
        let map = Data((0..<70_000).map { UInt8(truncatingIfNeeded: $0) })
        try write(folder, "current/a.xml", "<MudletPackage/>")
        try write(folder, "map/m.dat", map)
        try write(folder, "password", "hunter2")
        let archive = root.appendingPathComponent("Round Trip.zip")
        try ProfileArchive.export(folder, to: archive)

        let unpacked = try unpacked(ProfileArchive.unpack(archive, into: staging))

        #expect(unpacked.lastPathComponent == "Round Trip")
        #expect(try Data(contentsOf: unpacked.appendingPathComponent("map/m.dat")) == map)
        #expect(try FileManager.default.contentsOfDirectory(atPath: unpacked.path).sorted() == ["current", "map"])
    }

    @Test func leavesOutADesktopProfilesPasswordFilesAndMacOsForks() throws {
        let unpacked = try unpacked(
            unpack(
                zip(
                    ("Desk/current/a.xml", "x"),
                    ("Desk/password", "hunter2"),
                    ("Desk/irc_password", "irc"),
                    ("Desk/encryption_key", "key"),
                    ("Desk/passwords/", ""),
                    ("Desk/passwords/character_password.dat", "sealed"),
                    ("Desk/reconnect", "{}"),
                    ("Desk/pkg/password", "a package's"),
                    ("__MACOSX/Desk/._a.xml", "fork"),
                )))
        #expect(try FileManager.default.contentsOfDirectory(atPath: unpacked.path).sorted() == ["current", "pkg"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: staging.path) == ["Desk"])
    }

    @Test func checksAnArchiveWithoutWritingAndSaysWhatUnpackingItWouldAdd() throws {
        let archive = try file(
            zip(
                ("Desk/current/a.xml", "save"),
                ("Desk/map/m.dat", "a map"),
                ("Desk/password", "hunter2"),
                ("__MACOSX/Desk/._a.xml", "fork"),
            ))
        let before = tree(root)
        let checked = try ProfileArchive.check(archive)
        #expect(tree(root) == before, "nothing written")
        let contents = ProfileArchive.Contents(name: "Desk", files: 2, bytes: Int64("save".count + "a map".count))
        #expect(checked == .profile(contents))

        let unpacked = try unpacked(ProfileArchive.unpack(archive, into: staging))
        let files = tree(unpacked).filter { !$0.hasSuffix("/") }
        #expect(files.count == contents.files)
        let sizes = try files.map { try Data(contentsOf: unpacked.appendingPathComponent($0)).count }
        #expect(Int64(sizes.reduce(0, +)) == contents.bytes)
    }

    @Test func refusesAPathThatLeavesTheFolder() throws {
        for name in ["Evil/../../outside.txt", "/etc/evil", "Evil/./a", "Evil//a", "Evil\\..\\a", "Evil/a\u{0}b"] {
            try expectRefused(.unsafePath, zip(("Evil/current/a.xml", "x"), (name, "bad")), name)
        }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("outside.txt").path))
    }

    // Where Android's ZipInputStream throws a ZipException, ZIPFoundation finds an entry it cannot read
    @Test func refusesADamagedEntryAsNotAZip() throws {
        var bytes = try zip(("Evil/current/a.xml", "the save as it was written"), deflated: false)
        let at = try #require(bytes.range(of: Data("the save".utf8)))
        bytes[at.lowerBound] = UInt8(ascii: "T")
        try expectRefused(.notAZip, bytes)
    }

    @Test func refusesADuplicateEntry() throws {
        try expectRefused(.unsafePath, zip(("D/current/a.xml", "1"), ("D/current/a.xml", "2")))
    }

    // createDirectory and createFile would throw a file system error over it, where check found nothing wrong
    @Test func refusesAPathThatIsBothAFileAndAFolder() throws {
        try expectRefused(.unsafePath, zip(("P/current/a.xml", "x"), ("P/maps", "m"), ("P/maps/m.dat", "d")))
        try expectRefused(.unsafePath, zip(("P/current/a.xml", "x"), ("P/maps/m.dat", "d"), ("P/maps", "m")))
        try expectRefused(.unsafePath, zip(("P/current/a.xml", "x"), ("P/maps/", ""), ("P/Maps", "m")))
    }

    // As an export leaves a link out: unpacked, a link would be a file holding its target's path
    @Test func leavesOutALink() throws {
        let bytes = try zip([
            ("P/current/a.xml", Data("save".utf8), Date(), .file),
            ("P/current/latest.xml", Data("a.xml".utf8), Date(), .symlink),
        ])
        let folder = try unpacked(unpack(bytes))
        #expect(tree(folder) == ["current/", "current/a.xml"])
        try expectRefused(.noSave, zip([("P/current/latest.xml", Data("../../x.xml".utf8), Date(), .symlink)]))
    }

    // ZIPFoundation ends its entries at the first central directory record it cannot read, as if the archive ended there
    @Test func refusesAnArchiveWhoseEntriesEndBeforeItsCentralDirectoryDoes() throws {
        var bytes = try zip(("P/current/a.xml", "x"), ("P/map.dat", "m"), ("P/scripts.lua", "s"), deflated: false)
        let record = Data([0x50, 0x4B, 0x01, 0x02])
        let first = try #require(bytes.range(of: record))
        let second = try #require(bytes.range(of: record, in: first.upperBound..<bytes.endIndex))
        bytes[second.lowerBound] = 0
        try expectRefused(.notAZip, bytes)
    }

    // Python's zipfile with its ZIP64 end records, the end of central directory record's counts then set to 0xFFFF as
    // a zip of more than 65535 entries has them: the count is the ZIP64 record's
    @Test func countsTheEntriesAZip64RecordLists() throws {
        var bytes = try #require(
            Data(
                base64Encoded: """
                    UEsDBBQAAAAAAMlOk12DFtyMAQAAAAEAAAAPAAAAWi9jdXJyZW50L2EueG1seFBLAwQUAAAAAADJTpNdaPIB4QEAAAABAAAACQAAAFov\
                    bWFwLmRhdG1QSwECFAMUAAAAAADJTpNdgxbcjAEAAAABAAAADwAAAAAAAAAAAAAAgAEAAAAAWi9jdXJyZW50L2EueG1sUEsBAhQDFAAA\
                    AAAAyU6TXWjyAeEBAAAAAQAAAAkAAAAAAAAAAAAAAIABLgAAAFovbWFwLmRhdFBLBgYsAAAAAAAAAC0ALQAAAAAAAAAAAAIAAAAAAAAA\
                    AgAAAAAAAAB0AAAAAAAAAFYAAAAAAAAAUEsGBwAAAADKAAAAAAAAAAEAAABQSwUGAAAAAAIAAgB0AAAAVgAAAAAA
                    """))
        let end = try #require(bytes.range(of: Data([0x50, 0x4B, 0x05, 0x06]))).lowerBound
        bytes.replaceSubrange(end + 8..<end + 12, with: [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(try ProfileArchive.check(file(bytes)) == .profile(.init(name: "Z", files: 2, bytes: 2)))
    }

    // ZIPFoundation finds the end of central directory record further back than a zip's comment could put it
    @Test func countsTheEntriesOfAZipWithMoreAfterItThanACommentHolds() throws {
        let bytes = try zip(("T/current/a.xml", "x"), ("T/map.dat", "m")) + Data(count: 150_000)
        #expect(try ProfileArchive.check(file(bytes)) == .profile(.init(name: "T", files: 2, bytes: 2)))
    }

    @Test func refusesAFileAtTheTop() throws {
        try expectRefused(.notOneFolder, zip(("A/current/a.xml", "x"), ("loose.txt", "y")))
        try expectRefused(.notOneFolder, zip(("loose.txt", "y"), ("A/current/a.xml", "x")))
    }

    // Mudlet Web's export of several profiles at once
    @Test func refusesSeveralProfilesFoldersForWhatTheyAre() throws {
        try expectRefused(.severalFolders, zip(("A/current/a.xml", "x"), ("B/current/b.xml", "y")))
        try expectRefused(.severalFolders, zip(("A/current/a.xml", "x"), ("B/", "")))
    }

    // A zip's times are the wall clock where it was made, as desktop's unzip and Android's ZipEntry read and write
    // them, where ZIPFoundation would take them as UTC: off by the time zone, a save from a zip could pass newer ones
    @Test func aFilesTimeIsTheWallClockWhereTheZipWasMadeEachWay() throws {
        let newYork = try #require(TimeZone(identifier: "America/New_York"))
        let saved = Date(timeIntervalSince1970: 1_795_000_000)
        let offset = TimeInterval(newYork.secondsFromGMT(for: saved))
        let folder = try profile("Clock")
        try write(folder, "current/a.xml", "<MudletPackage/>")
        try FileManager.default.setAttributes(
            [.modificationDate: saved], ofItemAtPath: folder.appendingPathComponent("current/a.xml").path)
        let url = root.appendingPathComponent("clock.zip")
        try ProfileArchive.export(folder, to: url, timeZone: newYork)
        let entry = try #require(try Archive(url: url, accessMode: .read)["Clock/current/a.xml"])
        // ZIPFoundation reads the zip's wall clock as UTC
        #expect(entry.fileAttributes[.modificationDate] as? Date == saved + offset)

        let unpacked = try unpacked(
            ProfileArchive.unpack(url, into: staging, timeZone: newYork))
        #expect(try modified(unpacked.appendingPathComponent("current"), "a.xml") == saved)
    }

    // A zip from a zone whose clocks did not change can hold wall clocks in the hour this zone's skip: they keep their
    // order, among themselves and with a time after the change
    @Test func aWallClockInTheHourTheClocksSkipKeepsItsOrder() throws {
        let newYork = try #require(TimeZone(identifier: "America/New_York"))
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        func wall(_ hour: Int, _ minute: Int, _ second: Int = 0) throws -> Date {
            try #require(
                utc.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: hour, minute: minute, second: second))
            )
        }
        // A DOS time counts in twos of seconds
        let times = try [
            wall(1, 50), wall(1, 59, 58), wall(2, 0), wall(2, 10), wall(2, 30), wall(2, 59, 58), wall(3, 0),
        ]
        .map { ProfileArchive.moment($0, newYork) }
        #expect(times == times.sorted() && Set(times).count == times.count, "\(times)")
        #expect(times[1] == (try wall(6, 59, 58)), "before the change, as it was")
        #expect(times[6] == (try wall(7, 0)), "the change, as it was")
        // Qt's file times and QDir::Time sort by the millisecond, so each DOS time in the gap keeps one of its own
        let saves = try [wall(2, 0), wall(2, 0, 2)].map { ProfileArchive.moment($0, newYork) }
        let milliseconds = saves.map { ($0.timeIntervalSince1970 * 1000).rounded(.down) }
        #expect(milliseconds[0] < milliseconds[1], "\(saves)")
    }

    @Test func aWallClockInADayAZoneSkippedIsBeforeTheDayAfter() throws {
        let apia = try #require(TimeZone(identifier: "Pacific/Apia"))
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        let skipped = try #require(utc.date(from: DateComponents(year: 2011, month: 12, day: 30, hour: 12)))
        let next = try #require(utc.date(from: DateComponents(year: 2011, month: 12, day: 31, hour: 1)))
        #expect(ProfileArchive.moment(skipped, apia) < ProfileArchive.moment(next, apia))
    }

    // Just after the clocks go forward, the offset at the wall clock read as UTC is still the old one
    @Test func aTimeJustAfterTheClocksChangeComesBackAsItWas() throws {
        let newYork = try #require(TimeZone(identifier: "America/New_York"))
        let saved = Date(timeIntervalSince1970: 1_772_955_000)  // 2026-03-08 07:30 UTC, 03:30 EDT
        let folder = try profile("Spring")
        try write(folder, "current/a.xml", "<MudletPackage/>")
        try FileManager.default.setAttributes(
            [.modificationDate: saved], ofItemAtPath: folder.appendingPathComponent("current/a.xml").path)
        let url = root.appendingPathComponent("spring.zip")
        try ProfileArchive.export(folder, to: url, timeZone: newYork)

        let unpacked = try unpacked(ProfileArchive.unpack(url, into: staging, timeZone: newYork))
        #expect(try modified(unpacked.appendingPathComponent("current"), "a.xml") == saved)
    }

    // Mudlet loads the newest save and map by their files' times, and a folder zipped by hand lists autosave.xml and
    // autosave.dat after every dated save, so a file's time has to be the zip's, not the order it was written in
    @Test func keepsEachFilesTimeSoTheNewestSaveAndMapStayTheNewest() throws {
        let saved = Date(timeIntervalSince1970: 1_795_000_000)
        // ZIPFoundation writes these times as UTC's wall clock, so the zip is read as made where that is the time
        let utc = try #require(TimeZone(identifier: "UTC"))
        let unpacked = try unpacked(
            ProfileArchive.unpack(
                file(
                    zipDated(
                        ("Desk/current/2026-11-27#22-00-00.xml", saved),
                        ("Desk/current/autosave.xml", saved - 7_200),
                        ("Desk/map/2026-11-27#22-00-00map.dat", saved),
                        ("Desk/map/autosave.dat", saved - 300),
                    )), into: staging, timeZone: utc))
        func newest(_ folder: String) throws -> String? {
            let url = unpacked.appendingPathComponent(folder)
            return try FileManager.default.contentsOfDirectory(atPath: url.path)
                .max { try modified(url, $0) < modified(url, $1) }
        }
        #expect(try newest("current") == "2026-11-27#22-00-00.xml")
        #expect(try newest("map") == "2026-11-27#22-00-00map.dat")
        #expect(try modified(unpacked, "current/2026-11-27#22-00-00.xml") == saved)

        let again = root.appendingPathComponent("again.zip")
        try ProfileArchive.export(unpacked, to: again, timeZone: utc)
        try FileManager.default.removeItem(at: staging)
        let roundTrip = try self.unpacked(ProfileArchive.unpack(again, into: staging, timeZone: utc))
        #expect(try modified(roundTrip, "current/autosave.xml") == saved - 7_200)
    }

    @Test func refusesAFolderWithNoSave() throws {
        try expectRefused(.noSave, zip(("NoSave/map/m.dat", "x"), ("NoSave/current/notes.txt", "y")))
    }

    @Test func refusesWhatIsNotAZip() throws {
        try expectRefused(.notAZip, Data("just some text, not a zip".utf8))
        try expectRefused(.notAZip, zip())
    }

    @Test func refusesAnEntryNameThatIsNotUtf8RatherThanReadingItInAnotherEncoding() throws {
        var bytes = try zip(("A/current/\u{e9}.xml", "x"))
        // \u{e9} in UTF-8, made Latin-1's, as an archiver that writes the local code page does
        for i in bytes.indices.dropLast() where bytes[i] == 0xC3 && bytes[i + 1] == 0xA9 {
            bytes[i] = 0xE9
            bytes[i + 1] = UInt8(ascii: "x")
        }
        try expectRefused(.unreadableName, bytes)
    }

    @Test func refusesAZipBombByTheBytesItUnpacksNotTheSizeItClaims() throws {
        // Deflated zeros: a few KiB in the archive unpack to many megabytes
        let bomb = try zip(("Bomb/current/a.xml", String(repeating: "\u{0}", count: 8 * 1024 * 1024)))
        #expect(bomb.count < 100_000)
        try expectRefused(.tooLarge, bomb, maxBytes: 1024 * 1024)
        try expectRefused(.tooLarge, zip(("M/current/a.xml", "x"), ("M/b", "y"), ("M/c", "z")), maxEntries: 2)
    }

    @Test func namesAsMudletDoes() {
        #expect(ProfileArchive.usableName("Achaea (main) #2 & co._-"))
        for bad in ["", " lead", "trail ", ".", "a..b", "slash/name", "dé", "back\\slash"] {
            #expect(!ProfileArchive.usableName(bad), "\(bad)")
        }
    }

    @Test func findsATakenNameIgnoringCaseAndSuggestsAFreeOneAsDesktopsCopyDoes() {
        let profiles = ["Achaea", "Achaea1", "Game7", "Game8"]
        #expect(ProfileArchive.taken(profiles, "ACHAEA") == "Achaea")
        #expect(ProfileArchive.taken(profiles, "Other") == nil)
        #expect(ProfileArchive.freeName(profiles, "Achaea") == "Achaea2")
        #expect(ProfileArchive.freeName(profiles, "Game7") == "Game9")
        #expect(ProfileArchive.freeName(profiles, "Fresh") == "Fresh1")
    }

    @Test func installsUnderTheChosenNameAndNeverOverAnotherProfile() throws {
        let profiles = root.appendingPathComponent("profiles", isDirectory: true)
        try write(profiles.appendingPathComponent("Kept"), "current/old.xml", "old")
        let first = try unpacked(unpack(zip(("Kept/current/new.xml", "new"))))

        let error = #expect(throws: CocoaError.self) {
            try ProfileArchive.install(first, into: profiles, as: "kept")
        }
        #expect(error?.code == .fileWriteFileExists)
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: profiles.appendingPathComponent("Kept/current").path)
                == ["old.xml"])

        // A name with a path in it would put the profile outside the profiles folder
        let outside = #expect(throws: CocoaError.self) {
            try ProfileArchive.install(first, into: profiles, as: "../Outside")
        }
        #expect(outside?.code == .fileWriteInvalidFileName)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Outside").path))

        try ProfileArchive.install(first, into: profiles, as: "Kept Too")
        let installed = profiles.appendingPathComponent("Kept Too/current/new.xml")
        #expect(try String(contentsOf: installed, encoding: .utf8) == "new")
    }

    @Test func aSlashIsASeparatorWhateverCharacterItIsWrittenBesideAsTheFileSystemSplitsThere() throws {
        // U+0600 joins the slash after it into one Character, and U+0301 the slash before it: a path read by
        // Character would see no separator where the file system sees one
        let prepend = "\u{0600}"
        let combining = "\u{0301}"
        try expectRefused(
            .unsafePath,
            zip(("P/current/a.xml", "1"), ("P/x\(prepend)/../../\(combining)y\(prepend)/../../\(combining)evil", "bad"))
        )
        let checked = try ProfileArchive.check(
            file(zip(("Q\(prepend)/", ""), ("Q\(prepend)/current/a.xml", "<MudletPackage/>"))))
        guard case .profile(let contents) = checked else {
            Issue.record("refused: \(checked)")
            return
        }
        #expect(contents.name == "Q\(prepend)")
        // What check takes, unpack takes too: a folder whose name starts with a combining mark
        _ = try unpacked(unpack(zip(("\(combining)P/", ""), ("\(combining)P/current/a.xml", "<MudletPackage/>"))))
    }

    private func unpacked(_ result: ProfileArchive.Unpacked) throws -> URL {
        guard case .folder(let folder) = result else {
            Issue.record("not unpacked: \(result)")
            throw CocoaError(.fileReadUnknown)
        }
        return folder
    }

    private func unpack(
        _ bytes: Data, maxBytes: Int64 = ProfileArchive.maxBytes, maxEntries: Int = ProfileArchive.maxEntries
    ) throws -> ProfileArchive.Unpacked {
        try ProfileArchive.unpack(file(bytes), into: staging, maxBytes: maxBytes, maxEntries: maxEntries)
    }

    // Refused by unpack, and by check for the same reason, as a file opened from another app is checked before it is
    // unpacked
    private func expectRefused(
        _ refusal: ProfileArchive.Refusal, _ bytes: Data, _ message: String = "",
        maxBytes: Int64 = ProfileArchive.maxBytes, maxEntries: Int = ProfileArchive.maxEntries,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let archive = try file(bytes)
        let result = try ProfileArchive.unpack(archive, into: staging, maxBytes: maxBytes, maxEntries: maxEntries)
        if case .refused(refusal, _) = result {
        } else {
            Issue.record("\(message) \(refusal): \(result)", sourceLocation: sourceLocation)
        }
        #expect(tree(staging).isEmpty, "\(message) left files in staging", sourceLocation: sourceLocation)
        let checked = try ProfileArchive.check(archive, maxBytes: maxBytes, maxEntries: maxEntries)
        if case .refused(refusal, _) = checked {
        } else {
            Issue.record("\(message) \(refusal), checked: \(checked)", sourceLocation: sourceLocation)
        }
    }

    private var files = 0

    private func file(_ bytes: Data) throws -> URL {
        files += 1
        let url = root.appendingPathComponent("archive-\(files).zip")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try bytes.write(to: url)
        return url
    }

    private func zip(_ entries: (String, String)..., deflated: Bool = true) throws -> Data {
        try zip(entries.map { ($0.0, Data($0.1.utf8), Date()) }, deflated: deflated)
    }

    private func zipDated(_ entries: (String, Date)...) throws -> Data {
        try zip(entries.map { ($0.0, Data($0.0.utf8), $0.1) }, deflated: true)
    }

    private func zip(_ entries: [(String, Data, Date)], deflated: Bool) throws -> Data {
        try zip(entries.map { ($0.0, $0.1, $0.2, $0.0.hasSuffix("/") ? .directory : .file) }, deflated: deflated)
    }

    private func zip(_ entries: [(String, Data, Date, Entry.EntryType)], deflated: Bool = true) throws -> Data {
        let archive = try Archive(accessMode: .create)
        for (name, data, date, type) in entries {
            try archive.addEntry(
                with: name, type: type, uncompressedSize: Int64(data.count),
                modificationDate: date, compressionMethod: deflated && type == .file ? .deflate : .none,
                provider: { position, size in data.subdata(in: Int(position)..<Int(position) + size) })
        }
        return try #require(archive.data)
    }

    private func profile(_ name: String) throws -> URL {
        let folder = root.appendingPathComponent("profiles/\(name)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func write(_ folder: URL, _ path: String, _ text: String) throws {
        try write(folder, path, Data(text.utf8))
    }

    private func write(_ folder: URL, _ path: String, _ bytes: Data) throws {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url)
    }

    private func modified(_ folder: URL, _ path: String) throws -> Date {
        try ProfileArchive.modified(folder.appendingPathComponent(path))
    }

    // Every entry of the export of folder, in order, each checked to be inside the profile's folder
    private func export(_ folder: URL) throws -> [(name: String, data: Data)] {
        let url = root.appendingPathComponent("\(folder.lastPathComponent).zip")
        try ProfileArchive.export(folder, to: url)
        var entries: [(name: String, data: Data)] = []
        let archive = try Archive(url: url, accessMode: .read)
        for entry in archive {
            #expect(
                entry.path.hasPrefix("\(folder.lastPathComponent)/")
                    && !entry.path.split(separator: "/").contains(".."),
                "\(entry.path) is inside the profile's folder")
            var data = Data()
            _ = try archive.extract(entry) { data.append($0) }
            entries.append((entry.path, data))
        }
        return entries
    }
}

/// Every file and folder under folder, by path, a folder's ending in a slash; empty for no folder
func tree(_ folder: URL) -> [String] {
    guard let paths = FileManager.default.subpaths(atPath: folder.path) else { return [] }
    return paths.map { path in
        var isDirectory: ObjCBool = false
        _ = FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path, isDirectory: &isDirectory)
        return isDirectory.boolValue ? path + "/" : path
    }.sorted()
}
