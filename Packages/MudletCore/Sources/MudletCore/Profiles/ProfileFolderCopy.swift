import Foundation

#if canImport(FoundationXML)
    import FoundationXML
#endif

// Android's data/ProfileFolderCopy.kt.

/// A copy of a profile's folder as desktop Mudlet's connection dialog makes one (`dlgConnectionProfiles.cpp`): whole
/// is its Copy, settingsOnly its "Copy settings only". Each fills a new folder, for `ProfileArchive.install` to add
/// under the copy's name. Neither takes the profile's secrets and sign-ins (`ProfileArchive.credential`), which
/// desktop copies: a password goes to a copy only where the player asks for it, and an export leaves the same files
/// out.
public enum ProfileFolderCopy {
    /// The profile's data items desktop's "Copy settings only" takes, less its `password`
    public static let settingsItems = ["url", "port", "ssl_tsl", "login", "description"]

    /// The save desktop writes a profile's settings to in a copy of them: the copy's only one, so the one Mudlet loads
    public static let settingsSave = "Copied profile (settings only).xml"

    /// What became of the profile's settings in a settingsOnly copy
    public enum SettingsCopy: Sendable, Hashable {
        case copied
        /// The profile has no save, as one never opened: there were no settings to copy
        case noSave
        /// Its newest save could not be read, why saying what was wrong with it, so the copy has the settings items
        /// alone
        case unreadable(why: String)
    }

    /// Why extractSettings could not read a save
    public struct UnreadableSave: Error, Sendable, Hashable {
        public var why: String
    }

    /// Copies all source holds into the new folder target, as desktop's `copyFolder()`: each file keeps its date, by
    /// which Mudlet picks the newest save, and hidden files and folders are left out. So are links, which desktop
    /// follows, as one could reach files that are not the profile's; and the profile's secrets and sign-ins, of which
    /// desktop removes only the record of a saved sign-in from a copy, as its token stays with the profile it was
    /// saved for. A file that cannot be copied fails the copy with an error, where desktop leaves the copy
    /// incomplete: the caller removes target.
    public static func whole(_ source: URL, to target: URL) throws {
        guard ProfileArchive.isFolder(source) else { throw ProfileArchive.noFolder(source) }
        func copy(_ from: URL, _ to: URL, top: Bool) throws {
            try createNew(to)
            for name in try FileManager.default.contentsOfDirectory(atPath: from.path) where !hidden(name) {
                let child = from.appendingPathComponent(name)
                let type = try ProfileArchive.kind(of: child)
                if top && ProfileArchive.credential(name, isDirectory: type == .typeDirectory) { continue }
                if type == .typeDirectory {
                    try copy(child, to.appendingPathComponent(name), top: false)
                } else if type == .typeRegular {
                    try copyFile(child, to.appendingPathComponent(name))
                }
            }
        }
        try copy(source, target, top: true)
    }

    /// Copies into the new folder target what desktop's "Copy settings only" takes of source: the settings items,
    /// and the settings of its newest save (extractSettings) as the save settingsSave. An error leaves target for the
    /// caller to remove.
    public static func settingsOnly(_ source: URL, to target: URL) throws -> SettingsCopy {
        guard ProfileArchive.isFolder(source) else { throw ProfileArchive.noFolder(source) }
        try createNew(target)
        for item in settingsItems {
            let file = source.appendingPathComponent(item)
            if (try? ProfileArchive.kind(of: file)) == .typeRegular {
                try copyFile(file, target.appendingPathComponent(item))
            }
        }
        guard let save = try newestSave(source) else { return .noSave }
        let settings: Data
        do {
            settings = try extractSettings(Data(contentsOf: save, options: .mappedIfSafe))
        } catch let unreadable as UnreadableSave {
            return .unreadable(why: "\(save.lastPathComponent): \(unreadable.why)")
        }
        let current = target.appendingPathComponent("current", isDirectory: true)
        try createNew(current)
        try settings.write(to: current.appendingPathComponent(settingsSave), options: .withoutOverwriting)
        return .copied
    }

    private static func createNew(_ folder: URL) throws {
        if FileManager.default.fileExists(atPath: folder.path) {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: folder.path])
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    // The newest of the saves, as desktop's copy and Mudlet's loader pick it; a temporary file an interrupted save
    // left is not one. A profile never opened has no folder of them.
    private static func newestSave(_ profile: URL) throws -> URL? {
        let current = profile.appendingPathComponent("current", isDirectory: true)
        guard FileManager.default.fileExists(atPath: current.path) else { return nil }
        var newest: (date: Date, name: String, url: URL)?
        for name in try FileManager.default.contentsOfDirectory(atPath: current.path)
        where !hidden(name) && name.lowercased().hasSuffix(".xml") {
            let save = current.appendingPathComponent(name)
            guard try ProfileArchive.kind(of: save) == .typeRegular else { continue }
            let date = try ProfileArchive.modified(save)
            if let found = newest, (found.date, found.name) >= (date, name) { continue }
            newest = (date, name, save)
        }
        return newest?.url
    }

    // As Qt's QDir lists a folder for desktop's copy, which does not ask for the hidden
    private static func hidden(_ name: String) -> Bool { name.hasPrefix(".") }

    private static func copyFile(_ from: URL, _ to: URL) throws {
        try FileManager.default.copyItem(at: from, to: to)
        // FileManager keeps the date on Apple's systems but not on Linux
        try FileManager.default.setAttributes(
            [.modificationDate: ProfileArchive.modified(from)], ofItemAtPath: to.path)
    }

    /// The save read from save with its settings alone, as desktop's `extractSettingsFromProfile()` keeps them: the
    /// `MudletPackage` element with its attributes, and in it the first `HostPackage`, less the `Host`'s lists of
    /// installed packages and modules, which a copy of the settings does not have. Text that is only white space is
    /// dropped, as pugixml drops it for desktop. Throws for a file that is not a Mudlet save, is not well-formed XML
    /// or nests its elements deeper than maxDepth, saying what is wrong with it.
    public static func extractSettings(_ save: Data) throws(UnreadableSave) -> Data {
        guard plainProlog(save) else { throw UnreadableSave(why: "it does not begin as a Mudlet save does") }
        let writer = SettingsWriter()
        let parser = XMLParser(data: save)
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = writer
        let parsed = parser.parse()
        if let why = writer.refusal { throw UnreadableSave(why: why) }
        guard parsed else {
            throw UnreadableSave(why: parser.parserError.map { "\($0)" } ?? "it is not well-formed XML")
        }
        guard writer.finished else { throw UnreadableSave(why: "it has no \(SettingsWriter.root)") }
        return Data(writer.out.utf8)
    }

    private static let prologBytes = 1024

    /// Whether the save begins as desktop writes one. A document type that declares entities could make a small file
    /// expand without end, or name other files to read; with none declared, an entity is an error to the parser.
    private static func plainProlog(_ save: Data) -> Bool {
        var head = save.prefix(prologBytes)
        if head.starts(with: [0xEF, 0xBB, 0xBF]) { head = head.dropFirst(3) }
        // Bytes as characters: all that may come before the root is ASCII, after a UTF-8 byte order mark
        let text = String(String.UnicodeScalarView(head.map { Unicode.Scalar($0) }))
        // What desktop writes before the root element, each part optional
        let space = "[ \\t\\r\\n]*"
        let declaration = "(<\\?xml[^?]*\\?>)?"
        let documentType = "(<!DOCTYPE[ \\t\\r\\n]+MudletPackage\(space)>)?"
        guard
            let rootStart = try? NSRegularExpression(pattern: "<[A-Za-z_]"),
            let prolog = try? NSRegularExpression(
                pattern: "^\(space)\(declaration)\(space)\(documentType)\(space)$"),
            let root = rootStart.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count))
        else { return false }
        let before = NSRange(location: 0, length: root.range.location)
        return prolog.firstMatch(in: text, range: before) != nil
    }

    /// How deep extractSettings writes elements, far deeper than a save nests them: each is written a tab deeper than
    /// its parent, so a small file of elements nested without end would be written many times its size
    static let maxDepth = 32

    /// Writes the elements extractSettings keeps, laid out as pugixml writes a save: a tab for each level
    private final class SettingsWriter: NSObject, XMLParserDelegate {
        static let root = "MudletPackage"
        private static let hostPackage = "HostPackage"
        private static let host = "Host"
        private static let installed: Set<String> = ["mInstalledPackages", "mInstalledModules"]

        private final class Element {
            let name: String
            var hasChild = false
            var hasText = false

            init(_ name: String) { self.name = name }
        }

        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE \(root)>"
        /// What was wrong with the save, once the writer stopped the parser for it
        var refusal: String?
        /// Whether the root element has ended
        var finished = false

        // The elements being written, the root first
        private var open: [Element] = []
        // How deep the parser is in an element that is left out; 0 outside one
        private var skipped = 0
        private var hostPackageSeen = false
        // The last start tag still lacks its end: `>`, or ` />` for an element that turns out empty
        private var startTagOpen = false
        private var text = ""

        private func stop(_ parser: XMLParser, _ why: String) {
            refusal = why
            parser.abortParsing()
        }

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String] = [:]
        ) {
            if refusal != nil { return }
            if skipped > 0 {
                skipped += 1
                return
            }
            let kept: Bool
            switch open.count {
            case 0:
                guard name == Self.root else { return stop(parser, "the root element is \(name), not \(Self.root)") }
                kept = true
            case 1: kept = name == Self.hostPackage && !hostPackageSeen
            case 3 where open[2].name == Self.host: kept = !Self.installed.contains(name)
            default: kept = true
            }
            if !kept {
                skipped = 1
                return
            }
            if open.count >= maxDepth { return stop(parser, "elements nested deeper than \(maxDepth)") }
            if open.count == 1 { hostPackageSeen = true }
            writeText()
            closeStartTag()
            let parent = open.last
            parent?.hasChild = true
            if parent?.hasText != true { newLine(open.count) }
            out += "<\(name)"
            // The parser gives the attributes without their order, so they are written in one that does not change
            for (key, value) in attributes.sorted(by: { $0.key < $1.key }) {
                out += " \(key)=\""
                escape(value, attribute: true)
                out += "\""
            }
            startTagOpen = true
            open.append(Element(name))
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            // Only what is in the HostPackage is copied
            if refusal == nil && skipped == 0 && open.count >= 2 { text += string }
        }

        func parser(_ parser: XMLParser, foundCDATA block: Data) {
            if refusal == nil && skipped == 0 && open.count >= 2 { text += String(decoding: block, as: UTF8.self) }
        }

        func parser(
            _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
        ) {
            if refusal != nil { return }
            if skipped > 0 {
                skipped -= 1
                return
            }
            writeText()
            guard let element = open.popLast() else { return }
            if startTagOpen {
                out += " />"
                startTagOpen = false
            } else {
                if element.hasChild && !element.hasText { newLine(open.count) }
                out += "</\(element.name)>"
            }
            if open.isEmpty {
                out += "\n"
                finished = true
            }
        }

        private func writeText() {
            if text.unicodeScalars.contains(where: { !" \t\n\r".unicodeScalars.contains($0) }) {
                closeStartTag()
                escape(text, attribute: false)
                open.last?.hasText = true
            }
            text = ""
        }

        private func closeStartTag() {
            if startTagOpen { out += ">" }
            startTagOpen = false
        }

        private func newLine(_ level: Int) {
            out += "\n" + String(repeating: "\t", count: level)
        }

        private func escape(_ value: String, attribute: Bool) {
            for scalar in value.unicodeScalars {
                switch scalar {
                case "&": out += "&amp;"
                case "<": out += "&lt;"
                case ">": out += "&gt;"
                case "\"" where attribute: out += "&quot;"
                // Written as itself, a reader takes a carriage return for a line feed, and in an attribute a line
                // feed or a tab for a space
                case "\r": out += "&#13;"
                case "\n" where attribute, "\t" where attribute: out += "&#\(scalar.value);"
                default: out.unicodeScalars.append(scalar)
                }
            }
        }
    }
}
