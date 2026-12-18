import Foundation
import Testing

@testable import MudletCore

#if canImport(FoundationXML)
    import FoundationXML
#endif

// A profile's copies, as desktop's connection dialog makes them: Android's ProfileFolderCopyTest
@Suite final class ProfileFolderCopyTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("profile-copy-\(UUID().uuidString)", isDirectory: true)

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func aWholeCopyHoldsAllTheProfileDoesButItsPasswordsItsSignInAndWhatDesktopLeavesOut() throws {
        let source = try profile("Game")
        let map = Data((0..<300_000).map { UInt8($0 % 251) })
        try write(source, "current/2026-11-17#10-00-00.xml", save)
        try write(source, "map/2026-11-17#10-00-00map.dat", map)
        try write(source, "url", "game.example")
        try write(source, "autoreconnect", "2")
        try write(source, "password", "hunter2")
        try write(source, "irc_password", "irc secret")
        try write(source, "reconnect", "an account and its provider")
        try write(source, "encryption_key", "a key")
        try write(source, "passwords/0a1b2c.dat", "a stored password")
        // Only the profile's own data items: a package's file of the same name is the package's
        try write(source, "mypackage/password", "a package's")
        try write(source, "mypackage/reconnect", "a package's")
        try write(source, "mypackage/passwords/notes.txt", "a package's")
        try write(source, ".hidden", "hidden")
        try write(source, ".git/config", "hidden")
        try FileManager.default.createDirectory(
            at: source.appendingPathComponent("log"), withIntermediateDirectories: true)
        let target = root.appendingPathComponent("staging/Game1")

        try ProfileFolderCopy.whole(source, to: target)

        #expect(
            tree(target) == [
                "autoreconnect",
                "current/",
                "current/2026-11-17#10-00-00.xml",
                "log/",
                "map/",
                "map/2026-11-17#10-00-00map.dat",
                "mypackage/",
                "mypackage/password",
                "mypackage/passwords/",
                "mypackage/passwords/notes.txt",
                "mypackage/reconnect",
                "url",
            ])
        #expect(try Data(contentsOf: target.appendingPathComponent("map/2026-11-17#10-00-00map.dat")) == map)
        #expect(try read(target, "current/2026-11-17#10-00-00.xml") == save)
    }

    @Test func aWholeCopyKeepsEachFilesDateByWhichMudletPicksTheNewestSave() throws {
        let source = try profile("Dated")
        try write(source, "current/old.xml", save)
        try write(source, "current/new.xml", save)
        try date(source, "current/old.xml", 1_600_000_000)
        try date(source, "current/new.xml", 1_700_000_000)
        let target = root.appendingPathComponent("staging/Dated1")

        try ProfileFolderCopy.whole(source, to: target)

        #expect(
            try ProfileArchive.modified(target.appendingPathComponent("current/old.xml")).timeIntervalSince1970
                == 1_600_000_000)
        #expect(
            try ProfileArchive.modified(target.appendingPathComponent("current/new.xml")).timeIntervalSince1970
                == 1_700_000_000)
    }

    @Test func aWholeCopyLeavesOutALinkRatherThanFollowingItOutOfTheFolder() throws {
        let source = try profile("Linked")
        let outside = root.appendingPathComponent("outside")
        try write(outside, "private.txt", "not the profile's")
        try write(source, "current/a.xml", save)
        try link(source, "escape", to: outside)
        try link(source, "current/b.xml", to: outside.appendingPathComponent("private.txt"))
        let target = root.appendingPathComponent("staging/Linked1")

        try ProfileFolderCopy.whole(source, to: target)

        #expect(tree(target) == ["current/", "current/a.xml"])
    }

    @Test func aCopyIsOnlyOfAProfilesFolderIntoANewOne() throws {
        let source = try profile("Game")
        try write(source, "url", "game.example")
        let existing = root.appendingPathComponent("staging/Taken")
        try write(existing, "kept", "as it was")
        let none = root.appendingPathComponent("profiles/None")

        #expect(throws: CocoaError.self) {
            try ProfileFolderCopy.whole(none, to: self.root.appendingPathComponent("staging/a"))
        }
        #expect(throws: CocoaError.self) {
            try ProfileFolderCopy.settingsOnly(none, to: self.root.appendingPathComponent("staging/b"))
        }
        #expect(throws: CocoaError.self) { try ProfileFolderCopy.whole(source, to: existing) }
        #expect(throws: CocoaError.self) { try ProfileFolderCopy.settingsOnly(source, to: existing) }
        #expect(tree(existing) == ["kept"])
        #expect(tree(root.appendingPathComponent("staging")) == ["Taken/", "Taken/kept"])
    }

    @Test func aSettingsCopyTakesTheConnectionDetailsAndTheSettingsOfTheNewestSave() throws {
        let source = try profile("Game")
        try write(
            source, "current/2026-11-16#10-00-00.xml",
            save.replacingOccurrences(of: "game.example", with: "old.example"))
        try write(source, "current/2026-11-17#10-00-00.xml", save)
        // A save cut short leaves its temporary file, the newest there, which is no save
        try write(source, "current/2026-11-18#10-00-00.xml.AbCdEf", "<MudletPa")
        try date(source, "current/2026-11-16#10-00-00.xml", 1_600_000_000)
        try date(source, "current/2026-11-17#10-00-00.xml", 1_700_000_000)
        let items = ["url", "port", "ssl_tsl", "login", "description", "password", "irc_password", "autoreconnect"]
        for item in items + ["website"] {
            try write(source, item, "the \(item)")
        }
        try write(source, "map/2026-11-17#10-00-00map.dat", "a map")
        try write(source, "log/2026-11-17.txt", "a log")
        let target = root.appendingPathComponent("staging/Game1")

        #expect(try ProfileFolderCopy.settingsOnly(source, to: target) == .copied)

        #expect(
            tree(target) == [
                "current/", "current/Copied profile (settings only).xml", "description", "login", "port", "ssl_tsl",
                "url",
            ])
        #expect(try read(target, "login") == "the login")
        #expect(try read(target, "current/Copied profile (settings only).xml") == settings)
    }

    @Test func aSettingsCopyReadsNoLinkOutOfTheFolder() throws {
        let source = try profile("Linked")
        let outside = root.appendingPathComponent("outside")
        try write(outside, "private.txt", "not the profile's")
        try write(outside, "private.xml", save.replacingOccurrences(of: "game.example", with: "private.example"))
        try write(source, "url", "game.example")
        try write(source, "current/a.xml", save)
        try date(source, "current/a.xml", 1_600_000_000)
        try link(source, "login", to: outside.appendingPathComponent("private.txt"))
        try link(source, "current/b.xml", to: outside.appendingPathComponent("private.xml"))
        let target = root.appendingPathComponent("staging/Linked1")

        #expect(try ProfileFolderCopy.settingsOnly(source, to: target) == .copied)

        #expect(tree(target) == ["current/", "current/Copied profile (settings only).xml", "url"])
        #expect(try read(target, "current/Copied profile (settings only).xml") == settings)
    }

    @Test func aSettingsCopyOfAProfileNeverOpenedHasItsConnectionDetailsAlone() throws {
        let source = try profile("New")
        try write(source, "url", "game.example")
        try write(source, "port", "4000")
        let target = root.appendingPathComponent("staging/New1")

        #expect(try ProfileFolderCopy.settingsOnly(source, to: target) == .noSave)

        #expect(tree(target) == ["port", "url"])
    }

    @Test func aSaveThatCannotBeReadIsSaidAndNoPartOfItIsLeftToLoad() throws {
        var notUtf8 = Data(save.utf8)
        notUtf8[try #require(notUtf8.firstIndex(of: UInt8(ascii: "G")))] = 0xFF
        let broken: [(String, Data)] = [
            ("cut short", Data(save[..<(try #require(save.range(of: "</Host>"))).lowerBound].utf8)),
            (
                "another program's",
                Data("<?xml version=\"1.0\"?>\n<html><HostPackage><Host /></HostPackage></html>".utf8)
            ),
            ("not text in its encoding", notUtf8),
            ("empty", Data()),
        ]
        for (what, bytes) in broken {
            let source = try profile("Broken \(what)")
            try write(source, "url", "game.example")
            try write(source, "current/save.xml", bytes)
            let target = root.appendingPathComponent("staging/Broken \(what)")

            let copied = try ProfileFolderCopy.settingsOnly(source, to: target)

            guard case .unreadable(let why) = copied, why.hasPrefix("save.xml: ") else {
                Issue.record("\(what): \(copied)")
                continue
            }
            #expect(tree(target) == ["url"], "\(what)")
        }
    }

    @Test func aSaveWhoseDocumentTypeDeclaresAnythingIsNotRead() throws {
        let secret = root.appendingPathComponent("secret.txt")
        try write(root, "secret.txt", "not the profile's")
        let host =
            "<MudletPackage version=\"1.001\"><HostPackage><Host><name>&a;</name></Host></HostPackage></MudletPackage>"
        let prologs = [
            ("an entity that expands", "<!DOCTYPE MudletPackage [<!ENTITY a \"aaaaaaaaaa\">]>"),
            (
                "an entity read from a file",
                "<!DOCTYPE MudletPackage [<!ENTITY a SYSTEM \"\(secret.absoluteString)\">]>"
            ),
            ("a document type read from a file", "<!DOCTYPE MudletPackage SYSTEM \"\(secret.absoluteString)\">"),
            ("a comment before the root", "<!-- <MudletPackage> -->"),
        ]
        for (what, prolog) in prologs {
            #expect(throws: ProfileFolderCopy.UnreadableSave.self, "\(what)") {
                try ProfileFolderCopy.extractSettings(Data("<?xml version=\"1.0\"?>\(prolog)\(host)".utf8))
            }
        }
    }

    @Test func aSaveIsReadWithOrWithoutWhatDesktopWritesBeforeItsRoot() throws {
        let host = "<MudletPackage><HostPackage><Host><name>Game</name></Host></HostPackage></MudletPackage>"
        let prologs = [
            "", "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n",
            "\u{FEFF}<?xml version=\"1.0\"?><!DOCTYPE MudletPackage>\n",
            "<!DOCTYPE  MudletPackage >",
        ]
        for prolog in prologs {
            let settings = try ProfileFolderCopy.extractSettings(Data((prolog + host).utf8))

            #expect(
                String(decoding: settings, as: UTF8.self)
                    == "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE MudletPackage>\n<MudletPackage>\n"
                    + "\t<HostPackage>\n\t\t<Host>\n\t\t\t<name>Game</name>\n\t\t</Host>\n\t</HostPackage>\n"
                    + "</MudletPackage>\n", "\(prolog)")
        }
    }

    @Test func theSettingsReadBackAsTheyWereWhateverCharactersTheyHold() throws {
        // A carriage return, a tab and a line feed, markup's own characters, Mudlet's stand-in for a control character
        // (U+FFFC and a control picture), and a character outside the basic plane
        let value = "a\rb\tc\nd <&>\"' \u{FFFC}\u{241B} 😀 "
        let escaped = value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "\r", with: "&#13;").replacingOccurrences(of: "\t", with: "&#9;")
            .replacingOccurrences(of: "\n", with: "&#10;")
        let save =
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE MudletPackage>\n<MudletPackage version=\"1.001\">\n"
            + "\t<HostPackage>\n\t\t<Host mCommandSeparator=\"\(escaped)\">\n\t\t\t<name>\(escaped)</name>\n"
            + "\t\t\t<cdata><![CDATA[<raw> & ]]></cdata>\n\t\t\t<blank> \n\t</blank>\n\t\t</Host>\n\t</HostPackage>\n"
            + "</MudletPackage>\n"

        let read = try Read(ProfileFolderCopy.extractSettings(Data(save.utf8)))

        #expect(read.attributes["Host"]?["mCommandSeparator"] == value)
        #expect(read.text["name"] == value)
        #expect(read.text["cdata"] == "<raw> & ")
        // As pugixml reads a save for desktop's copy: text that is only white space is dropped
        #expect(read.text["blank"] == "")
    }

    @Test func aSaveNestedDeeperThanMudletWritesIsNotReadToBeWrittenManyTimesItsSize() {
        let nested = 5_000
        let save =
            "<MudletPackage><HostPackage><Host>" + String(repeating: "<a>", count: nested)
            + String(repeating: "</a>", count: nested) + "</Host></HostPackage></MudletPackage>"

        #expect(throws: ProfileFolderCopy.UnreadableSave.self) {
            try ProfileFolderCopy.extractSettings(Data(save.utf8))
        }
    }

    @Test func onlyTheFirstHostPackageIsKept() throws {
        let save =
            "<MudletPackage><HostPackage><Host><name>first</name></Host></HostPackage>"
            + "<HostPackage><Host><name>second</name></Host></HostPackage></MudletPackage>"

        let settings = String(decoding: try ProfileFolderCopy.extractSettings(Data(save.utf8)), as: UTF8.self)

        #expect(settings.contains("first") && !settings.contains("second"), "\(settings)")
    }

    /// The text and attributes of each element of a document, by the element's name, as another parser reads them
    private final class Read: NSObject, XMLParserDelegate {
        var text: [String: String] = [:]
        var attributes: [String: [String: String]] = [:]
        private var open: [String] = []

        init(_ document: Data) throws {
            super.init()
            let parser = XMLParser(data: document)
            parser.delegate = self
            try #require(parser.parse(), "\(String(describing: parser.parserError))")
        }

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String] = [:]
        ) {
            open.append(name)
            self.attributes[name] = attributes
            text[name] = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if let name = open.last { text[name, default: ""] += string }
        }

        func parser(_ parser: XMLParser, foundCDATA block: Data) {
            if let name = open.last { text[name, default: ""] += String(decoding: block, as: UTF8.self) }
        }

        func parser(
            _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
        ) {
            open.removeLast()
        }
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

    private func read(_ folder: URL, _ path: String) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)
    }

    private func date(_ folder: URL, _ path: String, _ seconds: TimeInterval) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: seconds)],
            ofItemAtPath: folder.appendingPathComponent(path).path)
    }

    private func link(_ folder: URL, _ path: String, to destination: URL) throws {
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent(path), withDestinationURL: destination)
    }

    // A save as Mudlet writes one, cut down: the profile's settings in its HostPackage, its items in the others
    private let save = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE MudletPackage>
        <MudletPackage version="1.001">
        \t<TriggerPackage>
        \t\t<Trigger isActive="yes" isFolder="no">
        \t\t\t<name>a trigger</name>
        \t\t\t<script>send("hello")</script>
        \t\t</Trigger>
        \t</TriggerPackage>
        \t<HostPackage>
        \t\t<Host autoClearCommandLineAfterSend="yes" mRawStreamDump="no" mEditorTheme="Mudlet">
        \t\t\t<name>Game</name>
        \t\t\t<mInstalledPackages>
        \t\t\t\t<string>generic_mapper</string>
        \t\t\t</mInstalledPackages>
        \t\t\t<mInstalledModules>
        \t\t\t\t<key>a module</key>
        \t\t\t\t<filepath>/somewhere/module.xml</filepath>
        \t\t\t</mInstalledModules>
        \t\t\t<url>game.example</url>
        \t\t\t<mLineDelimiter></mLineDelimiter>
        \t\t\t<wrapAt>100</wrapAt>
        \t\t\t<stopwatches />
        \t\t\t<mapInfoContributor>Short</mapInfoContributor>
        \t\t</Host>
        \t</HostPackage>
        \t<ScriptPackage />
        \t<VariablePackage>
        \t\t<HiddenVariables />
        \t</VariablePackage>
        </MudletPackage>

        """

    // The parser gives a Host's attributes without their order, so they are written by name, where pugixml keeps the
    // save's order
    private let settings = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE MudletPackage>
        <MudletPackage version="1.001">
        \t<HostPackage>
        \t\t<Host autoClearCommandLineAfterSend="yes" mEditorTheme="Mudlet" mRawStreamDump="no">
        \t\t\t<name>Game</name>
        \t\t\t<url>game.example</url>
        \t\t\t<mLineDelimiter />
        \t\t\t<wrapAt>100</wrapAt>
        \t\t\t<stopwatches />
        \t\t\t<mapInfoContributor>Short</mapInfoContributor>
        \t\t</Host>
        \t</HostPackage>
        </MudletPackage>

        """
}
