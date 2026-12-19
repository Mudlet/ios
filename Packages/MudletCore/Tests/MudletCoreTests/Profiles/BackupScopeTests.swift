import Foundation
import Testing
@testable import MudletCore

/// What of the engine's data goes into the device's backups, which iCloud and a move to a new iPhone both take
struct BackupScopeTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("backup-\(UUID().uuidString)")

    private func takes(_ path: String, isDirectory: Bool = false, latest: String? = nil) -> Bool {
        BackupScope.takes(path, isDirectory: isDirectory) { _ in latest }
    }

    @Test func takesTheProfilesMudletsSettingsAndOnlyEachProfilesLatestSaves() {
        #expect(takes("mudlet/Mudlet.ini"))
        #expect(takes("mudlet/profiles/My Game", isDirectory: true))
        #expect(takes("mudlet/profiles/My Game/url"))
        #expect(takes("mudlet/profiles/My Game/current/2026-11-18#10-00-00.xml", latest: "2026-11-18#10-00-00.xml"))
        #expect(takes("mudlet/profiles/My Game/map/new.dat", latest: "new.dat"))
        #expect(!takes("mudlet/profiles/My Game/current/2026-11-17#10-00-00.xml", latest: "2026-11-18#10-00-00.xml"))
        #expect(!takes("mudlet/profiles/My Game/map/old/2026-11-18#10-00-00map.dat", latest: "new.dat"))
        #expect(!takes("mudlet/profiles/A/map/x", latest: nil), "a folder with no save of its own has none to take")
    }

    @Test func leavesOutSecretsLogsAndThisDevicesEngineState() {
        for path in [
            "mudlet/profiles/My Game/password", "mudlet/profiles/My Game/IRC_password", "mudlet/profiles/My Game/reconnect",
            "mudlet/profiles/My Game/encryption_key", "engine-session.json", "engine-stopped", "something-new",
            "mudlet/profiles/My Game/../x", "mudlet/profiles/loose-file",
        ] {
            #expect(!takes(path), "\(path)")
        }
        #expect(!takes("mudlet/profiles/My Game/passwords", isDirectory: true))
        #expect(!takes("mudlet/profiles/My Game/log", isDirectory: true), "logs hold the game's text and what was typed")
    }

    @Test func theLatestSaveIsTheNewestXmlInCurrent_andTheNewestFileInMap() throws {
        let files = FileManager.default
        let current = root.appendingPathComponent("current")
        let map = root.appendingPathComponent("map")
        try files.createDirectory(at: current, withIntermediateDirectories: true)
        try files.createDirectory(at: map, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        func write(_ folder: URL, _ name: String, at seconds: TimeInterval) throws {
            let file = folder.appendingPathComponent(name)
            try Data("x".utf8).write(to: file)
            try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: seconds)], ofItemAtPath: file.path)
        }
        try write(current, "a.xml", at: 100)
        try write(current, "b.xml", at: 200)
        try write(current, "c.xml.AbCdEf", at: 300)
        try write(map, "z.dat", at: 50)
        try write(map, "y.dat", at: 50)
        #expect(BackupScope.latestSave(current) == "b.xml")
        #expect(BackupScope.latestSave(map) == "y.dat", "a tie goes to the first name")
        #expect(BackupScope.latestSave(root.appendingPathComponent("none")) == nil)
    }

    @Test func marksWhatABackupLeavesOut_andDoesNotGoIntoAFolderItLeavesOut() throws {
        let files = FileManager.default
        let game = root.appendingPathComponent("mudlet/profiles/My Game")
        try files.createDirectory(at: game.appendingPathComponent("log"), withIntermediateDirectories: true)
        try files.createDirectory(at: game.appendingPathComponent("current"), withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        for path in ["mudlet/Mudlet.ini", "mudlet/profiles/My Game/url", "mudlet/profiles/My Game/password",
                     "mudlet/profiles/My Game/log/x.html", "mudlet/profiles/My Game/current/1.xml", "engine-session.json"] {
            try Data("x".utf8).write(to: root.appendingPathComponent(path))
        }
        var marked: [String: Bool] = [:]
        BackupScope.mark(root) { url, excluded in
            marked[String(url.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))] = excluded
        }
        #expect(marked["mudlet/Mudlet.ini"] == false)
        #expect(marked["mudlet/profiles/My Game/url"] == false)
        #expect(marked["mudlet/profiles/My Game/current/1.xml"] == false)
        #expect(marked["mudlet/profiles/My Game/password"] == true)
        #expect(marked["engine-session.json"] == true)
        #expect(marked["mudlet/profiles/My Game/log"] == true)
        #expect(marked["mudlet/profiles/My Game/log/x.html"] == nil, "its folder is left out whole")
    }
}
